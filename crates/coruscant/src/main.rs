//! coruscant - CLI for the Coruscant DFIR VM framework.
//!
//! Manages the harness configuration directory (~/.coruscant by default,
//! overridable with $CORUSCANT_SECRETS_DIR) that the runner mounts
//! read-only into the VMs at /mnt/secrets, where the harness-config-link
//! service symlinks it into /root for omo and opencode.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::exit;

const HELP: &str = "\
coruscant - CLI for the Coruscant DFIR VM framework

Usage:
  coruscant <command>

Commands:
  init      Create the harness configuration skeleton (never overwrites
            existing files). The skeleton contains opencode and omo provider
            configs (API keys, base URLs, models) that get mounted read-only
            into the VMs.
  status    Show the resolved configuration directory, which files are
            present/missing, and how they are linked inside the VMs.

Configuration directory resolution:
  $CORUSCANT_SECRETS_DIR if set, otherwise $HOME/.coruscant

Environment:
  CORUSCANT_SECRETS_DIR   Override the configuration directory
  HOME                    Base for the default path
";

struct Template {
    rel: &'static str,
    body: &'static str,
    vm_link: &'static str,
}

const TEMPLATES: &[Template] = &[
    Template {
        rel: "omo/agent/auth.json",
        vm_link: "/root/.omo/agent/auth.json",
        body: r#"{
  // One entry per provider; "key" is the API key used by the omo agent.
  "openrouter": {
    "type": "api_key",
    "key": "PASTE_YOUR_OPENROUTER_KEY_HERE"
  }
}"#,
    },
    Template {
        rel: "omo/agent/models.json",
        vm_link: "/root/.omo/agent/models.json",
        body: r#"{
  // Custom providers: baseUrl (OpenAI-compatible endpoints), models.
  // The example below points at a self-hosted endpoint - edit or delete it.
  "providers": {
    "my-provider": {
      "name": "My Provider",
      "baseUrl": "http://127.0.0.1:8080/v1",
      "api": "openai-completions",
      "models": [
        { "id": "my-model", "name": "My Model" }
      ]
    }
  }
}"#,
    },
    Template {
        rel: "omo/agent/settings.json",
        vm_link: "/root/.omo/agent/settings.json",
        body: r#"{
  // Default model for the omo agent, as <provider>/<model-id>.
  "defaultModel": "my-provider/my-model",
  "defaultThinkingLevel": "medium"
}"#,
    },
    Template {
        rel: "omo/omo.jsonc",
        vm_link: "/root/.omo/omo.jsonc",
        body: r#"{
  // omo orchestrator mapping: main agent + delegated agents/categories.
  // The example pins everything on the provider defined in agent/models.json.
  "model_profile": "my-provider/my-model",
  "telemetry": false
}"#,
    },
    Template {
        rel: "opencode/auth.json",
        vm_link: "/root/.local/share/opencode/auth.json",
        body: r#"{
  // API keys for the opencode harness (interactive collaboration).
  "openrouter": {
    "type": "api_key",
    "key": "PASTE_YOUR_OPENROUTER_KEY_HERE"
  }
}"#,
    },
    Template {
        rel: "opencode/opencode.jsonc",
        vm_link: "/root/.config/opencode/opencode.jsonc",
        body: r#"{
  // OPTIONAL full override of the opencode config baked into the image
  // (hosts/forensic/home/root/dotfiles/opencode/opencode.jsonc).
  // Keep "plugin": ["oh-my-openagent"] and the herdr flow when editing.
  "$schema": "https://opencode.ai/config.json",
  "model": "my-provider/my-model",
  "provider": {
    "my-provider": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "My Provider",
      "options": {
        "baseURL": "http://127.0.0.1:8080/v1"
      },
      "models": {
        "my-model": { "tool_call": true }
      }
    }
  }
}"#,
    },
];

fn config_dir() -> PathBuf {
    match env::var("CORUSCANT_SECRETS_DIR") {
        Ok(dir) if !dir.trim().is_empty() => PathBuf::from(dir),
        _ => {
            let home = env::var("HOME").unwrap_or_else(|_| {
                eprintln!("coruscant: $HOME is not set");
                exit(78); // EX_CONFIG
            });
            PathBuf::from(home).join(".coruscant")
        }
    }
}

fn cmd_init() {
    let dir = config_dir();
    let mut created = 0usize;
    let mut skipped = 0usize;

    for template in TEMPLATES {
        let path = dir.join(template.rel);
        if path.exists() {
            skipped += 1;
            continue;
        }
        if let Some(parent) = path.parent() {
            if let Err(e) = fs::create_dir_all(parent) {
                eprintln!("coruscant: cannot create {}: {e}", parent.display());
                exit(73); // EX_CANTCREATE
            }
        }
        if let Err(e) = fs::write(&path, template.body) {
            eprintln!("coruscant: cannot write {}: {e}", path.display());
            exit(73);
        }
        created += 1;
        println!("created  {}", path.display());
    }

    println!();
    println!(
        "config dir: {} ({} created, {} already present)",
        dir.display(),
        created,
        skipped
    );
    println!(
        "next: fill in your API keys / base URLs in the files above, then run
  CORUSCANT_SECRETS_DIR={} nix run .#forensic -- dfir-autonomous
(the runner mounts it read-only at /mnt/secrets and links it into /root)",
        dir.display()
    );
    if skipped > 0 {
        println!(
            "\nnote: existing files were left untouched - edit them in place."
        );
    }
}

fn print_status(path: &Path, present: &mut bool) {
    match fs::metadata(path) {
        Ok(_) => {
            *present = true;
            println!("  present  {}", path.display());
        }
        Err(_) => println!("  MISSING  {}", path.display()),
    }
}

fn cmd_status() {
    let dir = config_dir();
    let exists = dir.is_dir();

    match env::var("CORUSCANT_SECRETS_DIR") {
        Ok(v) if !v.trim().is_empty() => {
            println!("config dir: {} (from $CORUSCANT_SECRETS_DIR)", dir.display())
        }
        _ => println!(
            "config dir: {} (default: $HOME/.coruscant)",
            dir.display()
        ),
    }

    if !exists {
        println!("  MISSING  the directory does not exist yet - run: coruscant init");
        exit(1);
    }

    println!("files (and where they are linked inside the VMs):");
    let mut any_present = false;
    for template in TEMPLATES {
        let path = dir.join(template.rel);
        let mut present = false;
        print_status(&path, &mut present);
        if present {
            any_present = true;
        }
        let marker = if present { "linked as " } else { "would link " };
        println!("             {} {}", marker, template.vm_link);
    }
    if any_present {
        println!(
            "\nthe runner mounts this directory read-only at /mnt/secrets;\n\
             run with: CORUSCANT_SECRETS_DIR={} nix run .#forensic",
            dir.display()
        );
    } else {
        println!("\nno configuration file present yet - run: coruscant init");
        exit(1);
    }
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("init") => cmd_init(),
        Some("status") => cmd_status(),
        Some(h) if h == "-h" || h == "--help" || h == "help" => print!("{}", HELP),
        Some(other) => {
            eprintln!("coruscant: unknown command '{}'\n", other);
            print!("{}", HELP);
            exit(64); // EX_USAGE
        }
        None => print!("{}", HELP),
    }
}
