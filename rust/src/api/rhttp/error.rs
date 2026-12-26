use std::error::Error;

#[derive(Clone, Debug)]
pub enum RhttpProblem {
    CalledOff,
    TimedOut,
    Redirects,
    Certificate,
    Connection,
    Other,
}

#[derive(Clone, Debug)]
pub struct RhttpError {
    pub problem: RhttpProblem,
    pub detail: String,
}

impl RhttpError {
    pub(crate) fn new(problem: RhttpProblem, detail: impl ToString) -> Self {
        RhttpError {
            problem,
            detail: detail.to_string(),
        }
    }

    pub(crate) fn of(error: reqwest::Error) -> Self {
        let detail = match error.source() {
            Some(cause) => format!("{cause:?}"),
            None => format!("{error:?}"),
        };
        let problem = if error.is_redirect() {
            RhttpProblem::Redirects
        } else if error.is_timeout() {
            RhttpProblem::TimedOut
        } else if detail.contains("InvalidCertificate") {
            // reqwest only identifies certificate errors by their text
            RhttpProblem::Certificate
        } else if error.is_connect() {
            RhttpProblem::Connection
        } else {
            RhttpProblem::Other
        };
        RhttpError { problem, detail }
    }
}
