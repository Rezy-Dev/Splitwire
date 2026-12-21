#[cfg(target_os = "linux")]
pub mod linux;
#[cfg(target_os = "macos")]
pub mod macos;
#[cfg(target_os = "windows")]
pub mod windows;

#[cfg(not(any(target_os = "linux", target_os = "windows", target_os = "macos")))]
compile_error!("Splitwire Desktop currently targets Linux, Windows and macOS.");

use std::sync::Arc;

use splitwire_core::NetworkProvider;

pub fn current_provider() -> Arc<dyn NetworkProvider> {
    #[cfg(target_os = "linux")]
    {
        Arc::new(linux::LinuxProvider::new())
    }
    #[cfg(target_os = "windows")]
    {
        Arc::new(windows::WindowsProvider::new())
    }
    #[cfg(target_os = "macos")]
    {
        Arc::new(macos::MacOsProvider::new())
    }
    #[cfg(not(any(target_os = "linux", target_os = "windows", target_os = "macos")))]
    {
        Arc::new(linux::LinuxProvider::new())
    }
}
