use wasmi::{Caller, Linker};

use super::{host_std, HostState};

pub(crate) fn link(linker: &mut Linker<HostState>) -> anyhow::Result<()> {
    linker.func_wrap("env", "abort", host_std::abort)?;
    linker.func_wrap("env", "print", host_std::print)?;

    linker.func_wrap("env", "sleep", host_std::sleep)?;

    linker.func_wrap(
        "env",
        "send_partial_result",
        |_: Caller<'_, HostState>, _value: i32| {},
    )?;

    Ok(())
}
