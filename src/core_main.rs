#[cfg(any(target_os = "windows", target_os = "macos"))]
use crate::client::translate;
use camellia_remote_protocol::{config, log};
#[cfg(windows)]
use tauri_winrt_notification::{Duration, Sound, Toast};

#[macro_export]
macro_rules! my_println{
    ($($arg:tt)*) => {
        #[cfg(not(windows))]
        println!("{}", format_args!($($arg)*));
        #[cfg(windows)]
        crate::platform::message_box(
            &format!("{}", format_args!($($arg)*))
        );
    };
}

fn read_secret(flag_name: &str, stdin_flag: bool) -> Result<zeroize::Zeroizing<String>, String> {
    use std::io::{BufRead, IsTerminal, Write};
    if stdin_flag || !std::io::stdin().is_terminal() {
        let mut line = String::new();
        let stdin = std::io::stdin();
        let mut handle = stdin.lock();
        handle
            .read_line(&mut line)
            .map_err(|e| format!("Failed to read {flag_name} from stdin: {e}"))?;
        let trimmed = line.trim_end_matches(&['\r', '\n'][..]);
        if trimmed.is_empty() {
            return Err(format!("Empty {flag_name} received from stdin"));
        }
        return Ok(zeroize::Zeroizing::new(trimmed.to_string()));
    }

    print!("Enter {flag_name}: ");
    std::io::stdout().flush().ok();

    #[cfg(unix)]
    {
        use std::os::fd::AsRawFd;
        let fd = std::io::stdin().as_raw_fd();
        let mut termios = std::mem::MaybeUninit::uninit();
        let rc = unsafe { libc::tcgetattr(fd, termios.as_mut_ptr()) };
        if rc == 0 {
            let mut termios = unsafe { termios.assume_init() };
            let original_c_lflag = termios.c_lflag;
            termios.c_lflag &= !libc::ECHO;
            unsafe { libc::tcsetattr(fd, libc::TCSANOW, &termios) };

            let mut line = String::new();
            let stdin = std::io::stdin();
            let res = stdin.lock().read_line(&mut line);

            // Restore echo
            termios.c_lflag = original_c_lflag;
            unsafe { libc::tcsetattr(fd, libc::TCSANOW, &termios) };
            println!();

            res.map_err(|e| format!("Failed to read {flag_name} from terminal: {e}"))?;
            let trimmed = line.trim_end_matches(&['\r', '\n'][..]);
            if trimmed.is_empty() {
                return Err(format!("Empty {flag_name} entered"));
            }
            return Ok(zeroize::Zeroizing::new(trimmed.to_string()));
        }
    }

    let mut line = String::new();
    let stdin = std::io::stdin();
    stdin
        .lock()
        .read_line(&mut line)
        .map_err(|e| format!("Failed to read {flag_name}: {e}"))?;
    let trimmed = line.trim_end_matches(&['\r', '\n'][..]);
    if trimmed.is_empty() {
        return Err(format!("Empty {flag_name} entered"));
    }
    Ok(zeroize::Zeroizing::new(trimmed.to_string()))
}

/// shared by Flutter startup paths
///
/// [Note]
/// If it returns [`None`], then the process will terminate, and flutter gui will not be started.
/// If it returns [`Some`], then the process will continue, and flutter gui will be started.
#[cfg(not(any(target_os = "android", target_os = "ios")))]
pub fn core_main() -> Option<Vec<String>> {
    if !crate::common::global_init() {
        return None;
    }
    #[cfg(windows)]
    if !crate::platform::windows::bootstrap() {
        // return None to terminate the process
        return None;
    }
    let mut args = Vec::new();
    let mut flutter_args = Vec::new();
    let mut i = 0;
    let mut _is_elevate = false;
    let mut _is_run_as_system = false;
    let mut _is_quick_support = false;
    let mut _is_flutter_invoke_new_connection = false;
    let mut no_server = false;
    let mut arg_exe = Default::default();
    for arg in std::env::args() {
        if i == 0 {
            arg_exe = arg;
        } else if i > 0 {
            #[cfg(feature = "flutter")]
            if [
                "--connect",
                "--play",
                "--file-transfer",
                "--view-camera",
                "--port-forward",
                "--terminal",
                "--rdp",
            ]
            .contains(&arg.as_str())
            {
                _is_flutter_invoke_new_connection = true;
            }
            if arg == "--elevate" {
                _is_elevate = true;
            } else if arg == "--run-as-system" {
                _is_run_as_system = true;
            } else if arg == "--quick_support" {
                _is_quick_support = true;
            } else if arg == "--no-server" {
                no_server = true;
            } else {
                args.push(arg);
            }
        }
        i += 1;
    }
    if let Some(pos) =
        std::env::args().position(|a| a == "--support-bundle" || a == "support-bundle")
    {
        let output_arg = std::env::args()
            .nth(pos + 1)
            .filter(|a| !a.starts_with("--"));
        let mut opts = crate::diagnostics::ClientSupportBundleOptions::default();
        if let Some(out) = output_arg {
            opts.output_path = Some(std::path::PathBuf::from(out));
        }
        let target_dir = std::env::current_dir().unwrap_or_else(|_| std::path::PathBuf::from("."));
        match crate::diagnostics::export_client_support_bundle(&target_dir, &opts) {
            Ok(bundle_path) => {
                println!(
                    "Successfully exported support bundle: {}",
                    bundle_path.display()
                );
                std::process::exit(0);
            }
            Err(e) => {
                eprintln!("Failed to export support bundle: {:#}", e);
                std::process::exit(1);
            }
        }
    }
    #[cfg(any(target_os = "linux", target_os = "windows"))]
    if args.is_empty() {
        #[cfg(target_os = "linux")]
        let should_check_start_tray = crate::check_process("--server", false);
        // We can use `crate::check_process("--server", false)` on Windows.
        // Because `--server` process is the System user's process. We can't get the arguments in `check_process()`.
        // We can assume that self service running means the server is also running on Windows.
        #[cfg(target_os = "windows")]
        let should_check_start_tray = crate::platform::is_self_service_running()
            && crate::platform::is_cur_exe_the_installed();
        if should_check_start_tray && !crate::check_process("--tray", true) {
            #[cfg(target_os = "linux")]
            camellia_remote_protocol::allow_err!(crate::platform::check_autostart_config());
            camellia_remote_protocol::allow_err!(crate::run_me(vec!["--tray"]));
        }
    }
    #[cfg(target_os = "linux")]
    #[cfg(feature = "flutter")]
    {
        let (k, v) = ("LIBGL_ALWAYS_SOFTWARE", "1");
        if config::option2bool(
            "allow-always-software-render",
            &config::Config::get_option("allow-always-software-render"),
        ) {
            std::env::set_var(k, v);
        } else {
            std::env::remove_var(k);
        }
    }
    #[cfg(windows)]
    if args.contains(&"--connect".to_string()) || args.contains(&"--view-camera".to_string()) {
        camellia_remote_protocol::platform::windows::start_cpu_performance_monitor();
    }
    #[cfg(feature = "flutter")]
    if _is_flutter_invoke_new_connection {
        return core_main_invoke_new_connection(std::env::args());
    }
    let click_setup = cfg!(windows) && args.is_empty() && crate::common::is_setup(&arg_exe);
    if click_setup && !config::is_disable_installation() {
        args.push("--install".to_owned());
        flutter_args.push("--install".to_string());
    }
    if args.contains(&"--noinstall".to_string()) {
        args.clear();
    }
    // The portable wrapper injects `--install` when its name ends with `install.exe`,
    // including `no-install.exe`. Drop the argument instead of exiting so disabled
    // clients can continue running as portable applications.
    if config::is_disable_installation() {
        args.retain(|arg| arg != "--install");
        flutter_args.retain(|arg| arg != "--install");
    }
    if args.len() > 0 {
        if args[0] == "--version" {
            println!("{}", crate::VERSION);
            return None;
        } else if args[0] == "--build-date" {
            println!("{}", crate::BUILD_DATE);
            return None;
        }
    }
    #[cfg(windows)]
    {
        _is_quick_support |= !crate::platform::is_installed()
            && args.is_empty()
            && (is_quick_support_exe(&arg_exe)
                || config::LocalConfig::get_option("pre-elevate-service") == "Y"
                || (!click_setup && crate::platform::is_elevated(None).unwrap_or(false)));
        crate::portable_service::client::set_quick_support(_is_quick_support);
    }
    let mut log_name = "".to_owned();
    // Keep portable-service logs under a stable directory name.
    let has_portable_service_shmem_arg = args
        .iter()
        .any(|arg| arg.starts_with("--portable-service-shmem-name="));
    if has_portable_service_shmem_arg {
        log_name = "portable-service".to_owned();
    } else if args.len() > 0 && args[0].starts_with("--") {
        let name = args[0].replace("--", "");
        if !name.is_empty() {
            log_name = name;
        }
    }
    crate::common::init_log(false, &log_name);

    // linux uni (url) go here.
    #[cfg(all(target_os = "linux", feature = "flutter"))]
    if args.len() > 0 && args[0].starts_with(&crate::get_uri_prefix()) {
        return try_send_by_dbus(args[0].clone());
    }

    #[cfg(windows)]
    if !crate::platform::is_installed()
        && args.is_empty()
        && _is_quick_support
        && !_is_elevate
        && !_is_run_as_system
    {
        use crate::portable_service::client;
        if let Err(e) = client::start_portable_service(client::StartPara::Direct) {
            log::error!("Failed to start portable service: {:?}", e);
        }
    }
    #[cfg(windows)]
    if !crate::platform::is_installed() && (_is_elevate || _is_run_as_system) {
        crate::platform::elevate_or_run_as_system(click_setup, _is_elevate, _is_run_as_system);
        return None;
    }
    if args.is_empty() || crate::common::is_empty_uni_link(&args[0]) {
        #[cfg(target_os = "macos")]
        {
            crate::platform::macos::try_remove_temp_update_dir(None);
        }

        #[cfg(windows)]
        {
            crate::platform::try_remove_temp_update_files();
            camellia_remote_protocol::config::PeerConfig::preload_peers();
        }
        if let Err(error) = crate::threading::spawn_named("host-server", move || {
            crate::start_server(false, no_server)
        }) {
            log::error!("event=thread_spawn_failed name=host-server error={error}");
            return None;
        }
    } else {
        #[cfg(any(target_os = "linux", target_os = "macos"))]
        // Root CLI management commands must talk to the user `--server` main IPC.
        // Example: `sudo rustdesk --option custom-rendezvous-server` should query the
        // user's IPC instead of root's `/tmp/<app>-0/ipc`; `connect()` still limits this
        // routing to empty-postfix main IPC only.
        let _user_main_ipc_scope = if crate::platform::is_installed()
            && is_root()
            && is_user_main_ipc_scope_cli_command(&args)
        {
            Some(crate::ipc::UserMainIpcScope::new())
        } else {
            None
        };

        #[cfg(windows)]
        {
            use crate::platform;
            if args[0] == "--wait-service" {
                if args.len() != 2 || !matches!(args[1].as_str(), "stopped" | "completed") {
                    std::process::exit(1);
                }
                if let Err(error) = platform::wait_service_stopped(args[1] == "completed") {
                    log::error!("Service operation failed: {error}");
                    std::process::exit(1);
                }
                return None;
            } else if args[0] == "--uninstall" {
                if let Err(err) = platform::uninstall_me(true) {
                    log::error!("Failed to uninstall: {}", err);
                    std::process::exit(1);
                }
                return None;
            } else if args[0] == "--update" {
                if config::is_disable_installation() {
                    return None;
                }

                let text = match platform::update_me(false) {
                    Ok(_) => "Updated successfully!".to_string(),
                    Err(err) => {
                        log::error!("Failed with error: {err}");
                        "Update failed!".to_string()
                    }
                };
                Toast::new(Toast::POWERSHELL_APP_ID)
                    .title(&config::APP_NAME.read().unwrap())
                    .text1(&translate(text))
                    .sound(Some(Sound::Default))
                    .duration(Duration::Short)
                    .show()
                    .ok();
                return None;
            } else if args[0] == "--after-install" {
                if let Err(err) = platform::run_after_install() {
                    log::error!("Failed to after-install: {}", err);
                    std::process::exit(1);
                }
                return None;
            } else if args[0] == "--before-uninstall" {
                if let Err(err) = platform::run_before_uninstall() {
                    log::error!("Failed to before-uninstall: {}", err);
                    std::process::exit(1);
                }
                return None;
            } else if args[0] == "--silent-install" {
                if config::is_disable_installation() {
                    return None;
                }
                let (printer_override, debug) = parse_silent_install_args(&args);
                let options = platform::get_silent_install_options(printer_override);
                let res = platform::install_me(options, "".to_owned(), true, debug);
                let failed = res.is_err();
                let text = match res {
                    Ok(_) => translate("Installation Successful!".to_string()),
                    Err(err) => {
                        println!("Failed with error: {err}");
                        translate("Installation failed!".to_string())
                    }
                };
                Toast::new(Toast::POWERSHELL_APP_ID)
                    .title(&config::APP_NAME.read().unwrap())
                    .text1(&text)
                    .sound(Some(Sound::Default))
                    .duration(Duration::Short)
                    .show()
                    .ok();
                if failed {
                    std::process::exit(1);
                }
                return None;
            } else if args[0] == "--uninstall-cert" {
                #[cfg(windows)]
                if let Err(e) = crate::platform::windows::uninstall_cert() {
                    log::error!("Failed to uninstall cert: {e:?}");
                    std::process::exit(1);
                }
                return None;
            } else if args[0] == "--install-idd" {
                #[cfg(windows)]
                if crate::virtual_display_manager::is_virtual_display_supported() {
                    camellia_remote_protocol::allow_err!(
                        crate::virtual_display_manager::camellia_idd::install_update_driver()
                    );
                }
                return None;
            } else if args[0] == "--portable-service" {
                crate::platform::elevate_or_run_as_system(
                    click_setup,
                    _is_elevate,
                    _is_run_as_system,
                );
                return None;
            } else if args[0] == "--uninstall-amyuni-idd" {
                #[cfg(windows)]
                camellia_remote_protocol::allow_err!(
                    crate::virtual_display_manager::amyuni_idd::uninstall_driver()
                );
                return None;
            } else if args[0] == "--install-remote-printer" {
                #[cfg(windows)]
                if crate::platform::is_win_10_or_greater() {
                    match remote_printer::install_update_printer(&crate::get_app_name()) {
                        Ok(_) => {
                            log::info!("Remote printer installed/updated successfully");
                        }
                        Err(e) => {
                            log::error!("Failed to install/update the remote printer: {}", e);
                        }
                    }
                } else {
                    log::error!("Win10 or greater required!");
                }
                return None;
            } else if args[0] == "--uninstall-remote-printer" {
                #[cfg(windows)]
                if crate::platform::is_win_10_or_greater() {
                    remote_printer::uninstall_printer(&crate::get_app_name());
                    log::info!("Remote printer uninstalled");
                }
                return None;
            }
        }
        #[cfg(target_os = "macos")]
        {
            use crate::platform;
            if args[0] == "--update" {
                if args.len() > 1 && args[1].ends_with(".dmg") {
                    let dmg_path = &args[1];
                    println!("Updating from DMG: {}", dmg_path);
                    match platform::update_from_dmg(dmg_path) {
                        Ok(_) => {
                            println!("Update process from DMG started successfully.");
                            // The new process will handle the rest. We can exit.
                        }
                        Err(err) => {
                            eprintln!("Failed to start update from DMG: {}", err);
                            log::error!("Failed to start update from DMG: {err}");
                            std::process::exit(1);
                        }
                    }
                } else {
                    println!("Starting update process...");
                    log::info!("Starting update process...");
                    match platform::update_me() {
                        Ok(_) => {
                            println!("{}", translate("Updated successfully!".to_string()));
                            log::info!("Updated successfully!");
                        }
                        Err(err) => {
                            eprintln!("Update failed with error: {}", err);
                            log::error!("Update failed with error: {err}");
                            std::process::exit(1);
                        }
                    };
                }
                return None;
            }
        }
        if args[0] == "--remove" {
            if args.len() == 2 {
                // sleep a while so that process of removed exe exit
                std::thread::sleep(std::time::Duration::from_secs(1));
                std::fs::remove_file(&args[1]).ok();
                return None;
            }
        } else if args[0] == "--tray" {
            if !crate::check_process("--tray", true) {
                crate::tray::start_tray();
            }
            return None;
        } else if args[0] == "--install-service" {
            log::info!("start --install-service");
            crate::platform::install_service();
            return None;
        } else if args[0] == "--uninstall-service" {
            log::info!("start --uninstall-service");
            crate::platform::uninstall_service(false, true);
            return None;
        } else if args[0] == "--recover-privacy" {
            log::info!("start --recover-privacy");
            let res = crate::privacy_mode::recover_privacy_mode_cli();
            if let Err(e) = res {
                eprintln!("Failed to recover privacy mode: {}", e);
                std::process::exit(1);
            } else {
                println!("Privacy mode successfully recovered.");
                std::process::exit(0);
            }
        } else if args[0] == "--service" {
            log::info!("start --service");
            crate::privacy_mode::recover_privacy_mode_on_startup();
            crate::start_os_service();
            return None;
        } else if args[0] == "--server" {
            log::info!("start --server with user {}", crate::username());
            #[cfg(target_os = "linux")]
            {
                camellia_remote_protocol::allow_err!(crate::platform::check_autostart_config());
                std::process::Command::new("pkill")
                    .arg("-f")
                    .arg(&format!("{} --tray", crate::get_app_name().to_lowercase()))
                    .status()
                    .ok();
                camellia_remote_protocol::allow_err!(crate::run_me(vec!["--tray"]));
            }
            crate::privacy_mode::recover_privacy_mode_on_startup();
            #[cfg(any(target_os = "linux", target_os = "windows"))]
            {
                crate::start_server(true, false);
            }
            #[cfg(target_os = "macos")]
            {
                let handler = match crate::threading::spawn_named("macos-server", move || {
                    crate::start_server(true, false)
                }) {
                    Ok(handler) => handler,
                    Err(error) => {
                        log::error!("event=thread_spawn_failed name=macos-server error={error}");
                        return None;
                    }
                };
                crate::tray::start_tray();
                // prevent server exit when encountering errors from tray
                camellia_remote_protocol::allow_err!(handler.join());
            }
            return None;
        } else if args[0] == "--import-config" {
            if args.len() == 2 {
                let path = std::path::Path::new(&args[1]);
                let abs_path = if path.is_absolute() {
                    path.to_path_buf()
                } else {
                    match std::env::current_dir() {
                        Ok(cur) => cur.join(path),
                        Err(err) => {
                            log::error!(
                                "Failed to resolve current directory for --import-config: {err}"
                            );
                            std::process::exit(1);
                        }
                    }
                };
                match abs_path.to_str() {
                    Some(filepath) => {
                        if let Err(err) = import_config(filepath) {
                            log::error!("Failed to import config: {err}");
                            std::process::exit(1);
                        }
                    }
                    None => {
                        log::error!(
                            "Failed to import config: path {} is not valid UTF-8",
                            abs_path.display()
                        );
                        std::process::exit(1);
                    }
                }
            } else {
                log::error!("--import-config requires a file path argument");
                std::process::exit(1);
            }
            return None;
        } else if args[0] == "--password" {
            if is_cli_setting_change_disabled() {
                println!("Settings are disabled!");
                return None;
            }
            if config::Config::is_disable_change_permanent_password() {
                println!("Changing permanent password is disabled!");
                return None;
            }
            if args.len() > 1 && args[1] != "--stdin" {
                eprintln!("Passing plaintext passwords as CLI arguments is disallowed for security (CRED-001). Use interactive prompt or pipe via stdin with `--stdin`.");
                return None;
            }
            if crate::platform::is_installed() && is_root() {
                let from_stdin = args.len() == 2 && args[1] == "--stdin";
                match read_secret("permanent password", from_stdin) {
                    Ok(pwd) => {
                        if let Err(err) = crate::ipc::set_permanent_password((*pwd).clone()) {
                            println!("{err}");
                        } else {
                            println!("Done!");
                        }
                    }
                    Err(err) => eprintln!("{err}"),
                }
            } else {
                println!("Installation and administrative privileges required!");
            }
            return None;
        } else if args[0] == "--set-unlock-pin" {
            if config::Config::is_disable_unlock_pin() {
                println!("Unlock PIN is disabled!");
                return None;
            }
            if args.len() > 1 && args[1] != "--stdin" {
                eprintln!("Passing plaintext unlock PIN as CLI arguments is disallowed for security (CRED-001). Use interactive prompt or pipe via stdin with `--stdin`.");
                return None;
            }
            #[cfg(feature = "flutter")]
            if crate::platform::is_installed() && is_root() {
                let from_stdin = args.len() == 2 && args[1] == "--stdin";
                match read_secret("unlock PIN", from_stdin) {
                    Ok(pin) => {
                        if let Err(err) = crate::ipc::set_unlock_pin((*pin).clone(), false) {
                            println!("{err}");
                        } else {
                            println!("Done!");
                        }
                    }
                    Err(err) => eprintln!("{err}"),
                }
            } else {
                println!("Installation and administrative privileges required!");
            }
            return None;
        } else if args[0] == "--get-id" {
            println!("{}", crate::ipc::get_id());
            return None;
        } else if args[0] == "--set-id" {
            if is_cli_setting_change_disabled() {
                println!("Settings are disabled!");
                return None;
            }
            if crate::common::is_change_id_disabled() {
                println!("Changing device ID is not supported by the remote rendezvous server");
                return None;
            }
            if args.len() == 2 {
                if crate::platform::is_installed() && is_root() {
                    let old_id = crate::ipc::get_id();
                    let mut res = crate::ui_interface::change_id_shared(args[1].to_owned(), old_id);
                    if res.is_empty() {
                        res = "Done!".to_owned();
                    }
                    println!("{}", res);
                } else {
                    println!("Installation and administrative privileges required!");
                }
            }
            return None;
        } else if args[0] == "--config" {
            if args.len() == 2 {
                if crate::platform::is_installed() && is_root() {
                    // encrypted string used in renaming exe.
                    let name = if args[1].ends_with(".exe") {
                        args[1].to_owned()
                    } else {
                        format!("{}.exe", args[1])
                    };
                    if let Ok(lic) = crate::custom_server::get_custom_server_from_string(&name) {
                        if !lic.host.is_empty() {
                            crate::ui_interface::set_option("key".into(), lic.key);
                            crate::ui_interface::set_option(
                                "custom-rendezvous-server".into(),
                                lic.host,
                            );
                            crate::ui_interface::set_option("api-server".into(), lic.api);
                            crate::ui_interface::set_option("relay-server".into(), lic.relay);
                        }
                    }
                } else {
                    println!("Installation and administrative privileges required!");
                }
            }
            return None;
        } else if args[0] == "--option" {
            if is_cli_setting_change_disabled() {
                println!("Settings are disabled!");
                return None;
            }
            if crate::platform::is_installed() && is_root() {
                if args.len() == 2 {
                    let options = crate::ipc::get_options();
                    println!("{}", options.get(&args[1]).unwrap_or(&"".to_owned()));
                } else if args.len() == 3 {
                    crate::ipc::set_option(&args[1], &args[2]);
                }
            } else {
                println!("Installation and administrative privileges required!");
            }
            return None;
        } else if args[0] == "--assign" {
            if config::Config::no_register_device() {
                println!("Cannot assign an unregistrable device!");
            } else if crate::platform::is_installed() && is_root() {
                let max = args.len() - 1;
                let token_arg_pos = args.iter().position(|x| x == "--token").unwrap_or(max);
                if token_arg_pos < max {
                    eprintln!("Passing API token directly as CLI argument is disallowed for security (CRED-001). Use interactive prompt or `--token-stdin`.");
                    return None;
                }
                let ab_pwd_pos = args
                    .iter()
                    .position(|x| x == "--address_book_password")
                    .unwrap_or(max);
                if ab_pwd_pos < max {
                    eprintln!("Passing address book password directly as CLI argument is disallowed for security (CRED-001). Use `--address_book_password-stdin`.");
                    return None;
                }
                let from_stdin = args.iter().any(|x| x == "--token-stdin" || x == "--stdin");
                let token = match read_secret("API token", from_stdin) {
                    Ok(t) => t,
                    Err(err) => {
                        eprintln!("{err}");
                        return None;
                    }
                };
                let id = crate::ipc::get_id();
                let uuid = crate::encode64(camellia_remote_protocol::get_uuid());
                let get_value = |c: &str| {
                    let pos = args.iter().position(|x| x == c).unwrap_or(max);
                    if pos < max {
                        Some(args[pos + 1].to_owned())
                    } else {
                        None
                    }
                };
                let user_name = get_value("--user_name");
                let strategy_name = get_value("--strategy_name");
                let address_book_name = get_value("--address_book_name");
                let address_book_tag = get_value("--address_book_tag");
                let address_book_alias = get_value("--address_book_alias");
                let address_book_password =
                    if args.iter().any(|x| x == "--address_book_password-stdin") {
                        read_secret("address book password", true)
                            .ok()
                            .map(|p| (*p).clone())
                    } else {
                        None
                    };
                let address_book_note = get_value("--address_book_note");
                let device_group_name = get_value("--device_group_name");
                let note = get_value("--note");
                let device_username = get_value("--device_username");
                let device_name = get_value("--device_name");
                let mut body = serde_json::json!({
                    "id": id,
                    "uuid": uuid,
                });
                let header = "Authorization: Bearer ".to_owned() + &token;
                if user_name.is_none()
                    && strategy_name.is_none()
                    && address_book_name.is_none()
                    && device_group_name.is_none()
                    && note.is_none()
                    && device_username.is_none()
                    && device_name.is_none()
                {
                    println!(
                        r#"At least one of the following options is required:
  --user_name
  --strategy_name
  --address_book_name
  --device_group_name
  --note
  --device_username
  --device_name"#
                    );
                } else {
                    if let Some(name) = user_name {
                        body["user_name"] = serde_json::json!(name);
                    }
                    if let Some(name) = strategy_name {
                        body["strategy_name"] = serde_json::json!(name);
                    }
                    if let Some(name) = address_book_name {
                        body["address_book_name"] = serde_json::json!(name);
                        if let Some(name) = address_book_tag {
                            body["address_book_tag"] = serde_json::json!(name);
                        }
                        if let Some(name) = address_book_alias {
                            body["address_book_alias"] = serde_json::json!(name);
                        }
                        if let Some(name) = address_book_password {
                            body["address_book_password"] = serde_json::json!(name);
                        }
                        if let Some(name) = address_book_note {
                            body["address_book_note"] = serde_json::json!(name);
                        }
                    }
                    if let Some(name) = device_group_name {
                        body["device_group_name"] = serde_json::json!(name);
                    }
                    if let Some(name) = note {
                        body["note"] = serde_json::json!(name);
                    }
                    if let Some(name) = device_username {
                        body["device_username"] = serde_json::json!(name);
                    }
                    if let Some(name) = device_name {
                        body["device_name"] = serde_json::json!(name);
                    }
                    let url = crate::ui_interface::get_api_server() + "/api/devices/cli";
                    match crate::post_request_sync(url, body.to_string(), &header) {
                        Err(err) => println!("{}", err),
                        Ok(text) => {
                            if text.is_empty() {
                                println!("Done!");
                            } else {
                                println!("{}", text);
                            }
                        }
                    }
                }
            } else {
                println!("Installation and administrative privileges required!");
            }
            return None;
        } else if args[0] == "--deploy" {
            if config::Config::no_register_device() {
                println!("Cannot deploy an unregistrable device!");
            } else if config::is_outgoing_only() {
                println!("Cannot deploy Outgoing-only clients.");
            } else if crate::platform::is_installed() && is_root() {
                let max = args.len() - 1;
                let pos = args.iter().position(|x| x == "--token").unwrap_or(max);
                if pos < max {
                    eprintln!("Passing deployment token directly as CLI argument is disallowed for security (CRED-001). Use interactive prompt or `--token-stdin`.");
                    return None;
                }
                let from_stdin = args.iter().any(|x| x == "--token-stdin" || x == "--stdin");
                let token = match read_secret("deployment token", from_stdin) {
                    Ok(t) => t,
                    Err(err) => {
                        eprintln!("{err}");
                        return None;
                    }
                };
                let get_value = |c: &str| {
                    let pos = args.iter().position(|x| x == c).unwrap_or(max);
                    if pos < max {
                        Some(args[pos + 1].to_owned())
                    } else {
                        None
                    }
                };
                // An empty --id (e.g. an unset var) would deploy a blank id; the Android flow guards this too (#15146).
                let new_id = get_value("--id").filter(|s| !s.is_empty());
                match crate::ui_interface::deploy_device((*token).clone(), new_id) {
                    crate::ui_interface::DeployResult::Ok => {
                        println!("Device deployed.");
                    }
                    crate::ui_interface::DeployResult::NotEnabled => {
                        println!("Server does not require deployment.");
                        std::process::exit(3);
                    }
                    crate::ui_interface::DeployResult::InvalidInput => {
                        println!("Invalid input.");
                        std::process::exit(5);
                    }
                    crate::ui_interface::DeployResult::IdTaken(id) => {
                        println!(
                            "Id `{}` is already used by another machine on the server.",
                            id
                        );
                        std::process::exit(6);
                    }
                    crate::ui_interface::DeployResult::Error(err) => {
                        println!("{}", err);
                        std::process::exit(1);
                    }
                }
            } else {
                println!("Installation and administrative privileges required!");
            }
            return None;
        } else if args[0] == "--check-hwcodec-config" {
            #[cfg(feature = "hwcodec")]
            crate::ipc::hwcodec_process();
            return None;
        } else if args[0] == "--terminal-helper" {
            // Terminal helper process - runs as user to create ConPTY
            // This is needed because ConPTY has compatibility issues with CreateProcessAsUserW
            #[cfg(target_os = "windows")]
            {
                let helper_args: Vec<String> = args[1..].to_vec();
                if let Err(e) = crate::server::terminal_helper::run_terminal_helper(&helper_args) {
                    log::error!("Terminal helper failed: {}", e);
                }
            }
            return None;
        } else if args[0] == "--cm" {
            // call connection manager to establish connections
            // meanwhile, return true to call flutter window to show control panel
            crate::ui_interface::start_option_status_sync();
        } else if args[0] == "--cm-no-ui" {
            #[cfg(feature = "flutter")]
            #[cfg(not(any(target_os = "android", target_os = "ios")))]
            {
                crate::ui_interface::start_option_status_sync();
                crate::flutter::connection_manager::start_cm_no_ui();
            }
            return None;
        } else if args[0] == "--whiteboard" {
            #[cfg(not(any(target_os = "android", target_os = "ios")))]
            {
                crate::whiteboard::run();
            }
            return None;
        } else if args[0] == "-gtk-sudo" {
            // rustdesk service kill `rustdesk --` processes
            #[cfg(target_os = "linux")]
            if args.len() > 2 {
                crate::platform::gtk_sudo::exec();
            }
            return None;
        }
    }
    //_async_logger_holder.map(|x| x.flush());
    #[cfg(feature = "flutter")]
    return Some(flutter_args);
}

pub fn import_config(path: &str) -> Result<(), String> {
    use camellia_remote_protocol::config::*;
    let path2_str = path.replace(".toml", "2.toml");
    let path2 = std::path::Path::new(&path2_str);
    let path_ref = std::path::Path::new(path);
    log::info!("import config from {:?} and {:?}", path_ref, path2);
    let config: Config = load_path(path_ref.into());
    if config.is_empty() {
        log::info!("Empty source config, skipped");
        return Err("Empty source config, skipped".to_string());
    }
    {
        match store_path(Config::file(), config) {
            Ok(()) => log::info!("config written"),
            Err(e) => {
                log::error!("Failed to store imported config: {}", e);
                return Err(format!("Failed to store imported config: {}", e));
            }
        }
    }
    if path2.exists() {
        let config2: Config2 = load_path(path2.into());
        match store_path(Config2::file(), config2) {
            Ok(()) => log::info!("config2 written"),
            Err(e) => {
                log::error!("Failed to store imported config2: {}", e);
                return Err(format!("Failed to store imported config2: {}", e));
            }
        }
    }
    Ok(())
}

/// invoke a new connection
///
/// [Note]
/// this is for invoke new connection from dbus.
/// If it returns [`None`], then the process will terminate, and flutter gui will not be started.
/// If it returns [`Some`], then the process will continue, and flutter gui will be started.
#[cfg(feature = "flutter")]
fn core_main_invoke_new_connection(mut args: std::env::Args) -> Option<Vec<String>> {
    let mut authority = None;
    let mut id = None;
    let mut param_array = vec![];
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--connect" | "--play" | "--file-transfer" | "--view-camera" | "--port-forward"
            | "--terminal" | "--rdp" => {
                authority = Some((&arg.to_string()[2..]).to_owned());
                id = args.next();
            }
            "--password" => {
                if let Some(_pwd) = args.next() {
                    log::warn!("Passing password via CLI connection arguments is disallowed for security (CRED-001). Parameter ignored.");
                }
            }
            "--relay" => {
                param_array.push(format!("relay=true"));
            }
            // inner
            "--switch_uuid" => {
                if let Some(switch_uuid) = args.next() {
                    param_array.push(format!("switch_uuid={switch_uuid}"));
                }
            }
            _ => {}
        }
    }
    let mut uni_links = Default::default();
    if let Some(authority) = authority {
        if let Some(mut id) = id {
            let app_name = crate::get_app_name();
            let ext = format!(".{}", app_name.to_lowercase());
            if id.ends_with(&ext) {
                id = id.replace(&ext, "");
            }
            let params = param_array.join("&");
            let params_flag = if params.is_empty() { "" } else { "?" };
            uni_links = format!(
                "{}{}/{}{}{}",
                crate::get_uri_prefix(),
                authority,
                id,
                params_flag,
                params
            );
        }
    }
    if uni_links.is_empty() {
        return None;
    }

    #[cfg(target_os = "linux")]
    return try_send_by_dbus(uni_links);

    #[cfg(windows)]
    {
        use winapi::um::winuser::WM_USER;
        let res = crate::platform::send_message_to_hnwd(
            &crate::platform::FLUTTER_RUNNER_WIN32_WINDOW_CLASS,
            &crate::get_app_name(),
            (WM_USER + 2) as _, // referred from unilinks desktop pub
            uni_links.as_str(),
            false,
        );
        return if res { None } else { Some(Vec::new()) };
    }
    #[cfg(target_os = "macos")]
    {
        return if let Err(_) = crate::ipc::send_url_scheme(uni_links) {
            Some(Vec::new())
        } else {
            None
        };
    }
}

#[cfg(all(target_os = "linux", feature = "flutter"))]
fn try_send_by_dbus(uni_links: String) -> Option<Vec<String>> {
    use crate::dbus::invoke_new_connection;

    match invoke_new_connection(uni_links) {
        Ok(()) => {
            return None;
        }
        Err(err) => {
            log::error!("{}", err.as_ref());
            // return Some to invoke this url by self
            return Some(Vec::new());
        }
    }
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn is_root() -> bool {
    #[cfg(windows)]
    {
        return crate::platform::is_elevated(None).unwrap_or_default()
            || crate::platform::is_root();
    }
    #[allow(unreachable_code)]
    crate::platform::is_root()
}

#[cfg(any(target_os = "linux", target_os = "macos", test))]
fn is_user_main_ipc_scope_cli_command(args: &[String]) -> bool {
    matches!(
        args.first().map(String::as_str),
        Some("--password")
            | Some("--set-unlock-pin")
            | Some("--get-id")
            | Some("--set-id")
            | Some("--config")
            | Some("--option")
            | Some("--assign")
            | Some("--deploy")
    )
}

#[inline]
fn is_cli_setting_change_disabled() -> bool {
    let option = config::keys::OPTION_ALLOW_COMMAND_LINE_SETTINGS_WHEN_SETTINGS_DISABLED;
    let allow_command_line_settings =
        config::option2bool(option, &crate::get_builtin_option(option));
    config::is_disable_settings() && !allow_command_line_settings
}

#[cfg(windows)]
fn parse_silent_install_args(args: &[String]) -> (Option<bool>, bool) {
    let mut printer_override = None;
    let mut debug = false;

    for arg in args.iter().skip(1) {
        match arg.as_str() {
            "printer=1" => printer_override = Some(true),
            "printer=0" => printer_override = Some(false),
            "debug" => debug = true,
            _ => {}
        }
    }

    (printer_override, debug)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(values: &[&str]) -> Vec<String> {
        values.iter().map(|value| value.to_string()).collect()
    }

    #[test]
    fn user_main_ipc_scope_cli_command_matches_management_commands_only() {
        for command in [
            "--password",
            "--set-unlock-pin",
            "--get-id",
            "--set-id",
            "--config",
            "--option",
            "--assign",
            "--deploy",
        ] {
            assert!(is_user_main_ipc_scope_cli_command(&args(&[command])));
        }

        for command in [
            "--service",
            "--server",
            "--tray",
            "--cm",
            "--check-hwcodec-config",
            "--connect",
        ] {
            assert!(!is_user_main_ipc_scope_cli_command(&args(&[command])));
        }
    }
}

/// Check if the executable is a Quick Support version.
/// Note: This function must be kept in sync with `libs/portable/src/main.rs`.
#[cfg(windows)]
#[inline]
fn is_quick_support_exe(exe: &str) -> bool {
    let exe = exe.to_lowercase();
    exe.contains("-qs-") || exe.contains("-qs.exe") || exe.contains("_qs.exe")
}
