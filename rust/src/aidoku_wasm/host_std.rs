use chrono::{DateTime, FixedOffset, Local, Locale, NaiveDate, NaiveDateTime, TimeZone, Utc};
use wasmi::{Caller, Linker};

use super::host_js::{ask, AidokuJsAction};
use super::memory;
use super::store::StoredValue;
use super::HostState;

pub(crate) fn print(mut caller: Caller<'_, HostState>, offset: i32, length: i32) {
    if offset < 0 || length < 0 {
        return;
    }
    let Some(mem) = caller.data().memory else { return };
    if let Ok(s) = memory::read_string(mem, &caller, offset, length) {
        (caller.data().handlers.print)(s.clone());
        caller.data_mut().last_print = Some(s);
    }
}

pub(crate) fn abort(caller: Caller<'_, HostState>) -> Result<(), wasmi::Error> {
    Err(wasmi::Error::new(
        caller
            .data()
            .last_print
            .clone()
            .unwrap_or_else(|| "source aborted".to_string()),
    ))
}

pub(crate) fn link(linker: &mut Linker<HostState>) -> anyhow::Result<()> {
    linker.func_wrap(
        "std",
        "destroy",
        |mut caller: Caller<'_, HostState>, desc: i32| {
            let action = match caller.data_mut().store.take(desc) {
                Some(StoredValue::JsContext) => AidokuJsAction::DestroyContext,
                Some(StoredValue::WebView) => AidokuJsAction::DestroyWebView,
                _ => return,
            };
            let _ = ask(&mut caller, desc, action);
        },
    )?;

    linker.func_wrap(
        "std",
        "buffer_len",
        |caller: Caller<'_, HostState>, desc: i32| -> i32 {
            caller
                .data()
                .store
                .as_bytes(desc)
                .map(|b| b.len() as i32)
                .unwrap_or(-1)
        },
    )?;

    linker.func_wrap(
        "std",
        "read_buffer",
        |mut caller: Caller<'_, HostState>, desc: i32, buffer: i32, size: i32| -> i32 {
            let bytes = match caller.data().store.as_bytes(desc) {
                Some(b) => b,
                None => return -1,
            };
            if size as usize > bytes.len() {
                return -2;
            }
            let mem = caller.data().memory.unwrap();
            match memory::write_bytes(mem, &mut caller, buffer, &bytes[..size as usize]) {
                Ok(()) => 0,
                Err(_) => -3,
            }
        },
    )?;

    linker.func_wrap("std", "current_date", |_: Caller<'_, HostState>| -> f64 {
        Utc::now().timestamp_millis() as f64 / 1000.0
    })?;

    linker.func_wrap("std", "utc_offset", |_: Caller<'_, HostState>| -> i64 {
        -i64::from(Local::now().offset().local_minus_utc())
    })?;

    linker.func_wrap(
        "std",
        "parse_date",
        |caller: Caller<'_, HostState>,
         sptr: i32,
         slen: i32,
         fptr: i32,
         flen: i32,
         lptr: i32,
         llen: i32,
         tzptr: i32,
         tzlen: i32|
         -> f64 {
            let mem = caller.data().memory.unwrap();
            let string = match memory::read_string(mem, &caller, sptr, slen) {
                Ok(s) => s,
                Err(_) => return -5.0,
            };
            let format = match memory::read_string(mem, &caller, fptr, flen) {
                Ok(s) => s,
                Err(_) => return -5.0,
            };
            let named = |ptr: i32, len: i32| {
                (len > 0).then(|| memory::read_string(mem, &caller, ptr, len).ok()).flatten()
            };
            let (locale, timezone) = (named(lptr, llen), named(tzptr, tzlen));
            parse_date(&string, &format, locale.as_deref(), timezone.as_deref()).unwrap_or(-5.0)
        },
    )?;

    linker.func_wrap("std", "print", print)?;
    linker.func_wrap("std", "abort", abort)?;

    linker.func_wrap("std", "sleep", sleep)?;

    linker.func_wrap(
        "std",
        "send_partial_result",
        |_: Caller<'_, HostState>, _value: i32| {},
    )?;

    Ok(())
}

const MAX_SLEEP_SECONDS: i32 = 5;

pub(crate) fn sleep(caller: Caller<'_, HostState>, seconds: i32) {
    let handle = caller.data().tokio_handle.clone();
    handle.block_on(tokio::time::sleep(std::time::Duration::from_secs(
        seconds.clamp(0, MAX_SLEEP_SECONDS) as u64,
    )));
}

fn icu_to_chrono(pattern: &str) -> String {
    let chars: Vec<char> = pattern.chars().collect();
    let mut out = String::new();
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if c == '\'' {
            if chars.get(i + 1) == Some(&'\'') {
                out.push('\'');
                i += 2;
                continue;
            }
            i += 1;
            while i < chars.len() {
                if chars[i] == '\'' {
                    if chars.get(i + 1) == Some(&'\'') {
                        out.push('\'');
                        i += 2;
                        continue;
                    }
                    break;
                }
                if chars[i] == '%' {
                    out.push('%');
                }
                out.push(chars[i]);
                i += 1;
            }
            i += 1;
        } else if c.is_ascii_alphabetic() {
            let n = chars[i..].iter().take_while(|&&x| x == c).count();
            let piece = match (c, n) {
                ('y' | 'u', 2) => "%y",
                ('y' | 'u', _) => "%Y",
                ('M' | 'L', 1 | 2) => "%m",
                ('M' | 'L', _) => "%B",
                ('d', _) => "%d",
                ('D', _) => "%j",
                ('H', _) => "%H",
                ('h', _) => "%I",
                ('m', _) => "%M",
                ('s', _) => "%S",
                ('S', 3) => "%3f",
                ('S', 6) => "%6f",
                ('S', _) => "%f",
                ('a', _) => "%p",
                ('E', _) => "%A",
                ('Z' | 'X' | 'x', 1..=2) => "%z",
                ('Z' | 'X' | 'x', _) => "%:z",
                ('z', _) => "%Z",
                ('G', _) => "",
                _ => {
                    out.extend(std::iter::repeat(c).take(n));
                    ""
                }
            };
            out.push_str(piece);
            i += n;
        } else {
            if c == '%' {
                out.push('%');
            }
            out.push(c);
            i += 1;
        }
    }
    out
}

fn parse_offset(tz: &str) -> Option<FixedOffset> {
    let rest = tz.trim().trim_start_matches("UTC").trim_start_matches("GMT");
    let sign = match rest.chars().next()? {
        '+' => 1,
        '-' => -1,
        _ => return None,
    };
    let digits: String = rest[1..].chars().filter(|c| c.is_ascii_digit()).collect();
    let (h, m) = match digits.len() {
        1 | 2 => (digits.parse::<i32>().ok()?, 0),
        4 => (digits[..2].parse::<i32>().ok()?, digits[2..].parse::<i32>().ok()?),
        _ => return None,
    };
    FixedOffset::east_opt(sign * (h * 3600 + m * 60))
}

fn moment_of(time: NaiveDateTime, timezone: Option<&str>) -> Option<f64> {
    fn at<T: TimeZone>(time: NaiveDateTime, zone: T) -> Option<i64> {
        zone.from_local_datetime(&time).earliest().map(|at| at.timestamp_millis())
    }
    let name = timezone.unwrap_or("current");
    let millis = if name == "current" {
        at(time, Local)
    } else if let Ok(zone) = name.parse::<chrono_tz::Tz>() {
        at(time, zone)
    } else {
        at(time, parse_offset(name).unwrap_or(FixedOffset::east_opt(0)?))
    };
    millis.map(|millis| millis as f64 / 1000.0)
}

fn locale_of(name: &str) -> Option<Locale> {
    let name = name.replace('-', "_");
    let language = name.split('_').next()?;
    let country = match language {
        "ar" => "EG",
        "cs" => "CZ",
        "da" => "DK",
        "el" => "GR",
        "ja" => "JP",
        "ko" => "KR",
        "sv" => "SE",
        "uk" => "UA",
        "vi" => "VN",
        "zh" => "CN",
        _ => &language.to_uppercase(),
    };
    Locale::try_from(name.as_str())
        .or_else(|_| Locale::try_from(format!("{language}_{country}").as_str()))
        .ok()
}

fn in_english(text: &str, locale: Locale) -> String {
    let mut names: Vec<(Vec<char>, String)> = (1..=12)
        .filter_map(|n| NaiveDate::from_ymd_opt(2024, n, n))
        .flat_map(|day| {
            ["%B", "%b", "%A", "%a"].map(|name| {
                let theirs = day.format_localized(name, locale).to_string();
                (theirs.to_lowercase().chars().collect(), day.format(name).to_string())
            })
        })
        .filter(|(theirs, _): &(Vec<char>, String)| theirs.iter().any(|c| c.is_alphabetic()))
        .collect();
    names.sort_by_key(|(theirs, _)| std::cmp::Reverse(theirs.len()));
    let written: Vec<char> = text.chars().collect();
    let lower: Vec<char> = written.iter().map(|c| c.to_lowercase().next().unwrap_or(*c)).collect();
    let mut out = String::new();
    let mut at = 0;
    while at < written.len() {
        let begins = at == 0 || !written[at - 1].is_alphabetic();
        let name = names.iter().find(|(theirs, _)| begins && lower[at..].starts_with(theirs));
        match name {
            Some((theirs, ours)) => {
                out.push_str(ours);
                at += theirs.len();
            }
            None => {
                out.push(written[at]);
                at += 1;
            }
        }
    }
    out
}

fn parse_date(
    string: &str,
    format: &str,
    locale: Option<&str>,
    timezone: Option<&str>,
) -> Option<f64> {
    let translated = locale
        .filter(|locale| !locale.starts_with("en"))
        .and_then(locale_of)
        .map(|locale| in_english(string, locale));
    let chrono_format = icu_to_chrono(format);
    for string in translated.as_deref().into_iter().chain([string]) {
        for f in [chrono_format.as_str(), format] {
            if let Ok(at) = DateTime::parse_from_str(string, f) {
                return Some(at.timestamp_millis() as f64 / 1000.0);
            }
            if let Ok(time) = NaiveDateTime::parse_from_str(string, f) {
                return moment_of(time, timezone);
            }
            if let Ok(day) = NaiveDate::parse_from_str(string, f) {
                return moment_of(day.and_hms_opt(0, 0, 0)?, timezone);
            }
        }
    }
    DateTime::parse_from_rfc3339(string)
        .ok()
        .map(|dt| dt.timestamp_millis() as f64 / 1000.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn translates_icu_patterns() {
        assert_eq!(icu_to_chrono("yyyy-MM-dd'T'HH:mm:ss"), "%Y-%m-%dT%H:%M:%S");
        assert_eq!(icu_to_chrono("d MMM yyyy"), "%d %B %Y");
        assert_eq!(icu_to_chrono("MMMM d, yyyy 'at' h:mm a"), "%B %d, %Y at %I:%M %p");
    }

    #[test]
    fn date_only_formats_read_as_midnight() {
        assert_eq!(parse_date("2024-03-05", "yyyy-MM-dd", None, Some("UTC")), Some(1709596800.0));
        assert_eq!(parse_date("5 Mar 2024", "d MMM yyyy", None, Some("UTC")), Some(1709596800.0));
    }

    #[test]
    fn applies_the_timezone() {
        assert_eq!(
            parse_date("2024-03-05", "yyyy-MM-dd", None, Some("GMT+8")),
            Some(1709596800.0 - 8.0 * 3600.0)
        );
    }

    #[test]
    fn a_zone_and_a_language_are_read_by_their_names() {
        let noon = |zone| parse_date("2024-07-05 12:00", "yyyy-MM-dd HH:mm", None, Some(zone)).unwrap();
        assert_eq!(noon("UTC") - noon("Asia/Taipei"), 8.0 * 3600.0);
        assert_eq!(noon("UTC") - noon("Europe/Rome"), 2.0 * 3600.0);
        assert_eq!(noon("current"), parse_date("2024-07-05 12:00", "yyyy-MM-dd HH:mm", None, None).unwrap());
        for (written, format, language) in [
            ("5 de marzo de 2024", "d 'de' MMMM 'de' yyyy", "es_ES"),
            ("5 Marzo 2024", "d MMMM yyyy", "it"),
            ("5 mars 2024", "d MMM yyyy", "fr"),
            ("5 марта 2024", "d MMMM yyyy", "ru_RU"),
            ("March 5, 2024", "MMM d, yyyy", "ja_JP"),
            ("Mar 5, 2024", "MMMM d, yyyy", "en_US_POSIX"),
        ] {
            assert_eq!(
                parse_date(written, format, Some(language), Some("UTC")),
                Some(1709596800.0),
                "{written}"
            );
        }
    }

    #[test]
    fn unreadable_dates_fail() {
        assert_eq!(parse_date("soon", "yyyy-MM-dd", None, None), None);
    }
}
