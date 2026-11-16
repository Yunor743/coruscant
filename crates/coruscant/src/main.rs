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
        rel: "opencode/auth.json",
        vm_link: "/root/.local/share/opencode/auth.json (+ /root/.omo/agent/auth.json)",
        body: r#"{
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
  // This file is the single source of truth: the omo orchestrator is synced
  // from it at every dfir-autonomous launch (providers, base URLs, models
  // and API keys are imported from here).
  "$schema": "https://opencode.ai/config.json",
  "model": "openrouter/z-ai/glm-5.3-flash",
  // Self-hosted / proxy providers: add them like this, then set
  // "model": "my-provider/my-model" above.
  // "provider": {
  //   "my-provider": {
  //     "npm": "@ai-sdk/openai-compatible",
  //     "name": "My Provider",
  //     "options": { "baseURL": "http://127.0.0.1:8080/v1" },
  //     "models": { "my-model": { "tool_call": true } }
  //   }
  // }
}"#,
    },
];

// omo customization is OPTIONAL: example files (never linked - only
// omo/agent/* and omo/omo.jsonc are consumed by harness-config-link).
const OMO_EXAMPLES: &[(&str, &str)] = &[
    ("omo/examples/auth.json.example", r#"{
  "openrouter": {
    "type": "api_key",
    "key": "PASTE_YOUR_OPENROUTER_KEY_HERE"
  }
}"#),
    ("omo/examples/models.json.example", r#"{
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
}"#),
    ("omo/examples/omo.jsonc.example", r#"{
  // https://raw.githubusercontent.com/code-yeongyu/oh-my-openagent/dev/assets/omo.schema.json

  // Main agent pinned to GLM 5.3 Flash via OpenRouter
  "model_profile": "openrouter/z-ai/glm-5.3-flash",

  // Curated agents and reviewers: all on GLM 5.3 Flash
  "agents": {
    "explore":                  { "model": "openrouter/z-ai/glm-5.3-flash" },
    "librarian":                { "model": "openrouter/z-ai/glm-5.3-flash" },
    "plan-consultant":          { "model": "openrouter/z-ai/glm-5.3-flash", "reasoning": "medium" },
    "plan-reviewer":            { "model": "openrouter/z-ai/glm-5.3-flash", "reasoning": "high" },
    "omo-native-code-reviewer": { "model": "openrouter/z-ai/glm-5.3-flash", "reasoning": "high" }
  },

  // Delegation categories: all on GLM 5.3 Flash
  "categories": {
    "architect":          { "model": "openrouter/z-ai/glm-5.3-flash", "reasoning": "max" },
    "visual-engineering": { "model": "openrouter/z-ai/glm-5.3-flash" },
    "ultrabrain":         { "model": "openrouter/z-ai/glm-5.3-flash", "reasoning": "max" },
    "deep-low":           { "model": "openrouter/z-ai/glm-5.3-flash", "reasoning": "low" },
    "deep-high":          { "model": "openrouter/z-ai/glm-5.3-flash", "reasoning": "high" },
    "artistry":           { "model": "openrouter/z-ai/glm-5.3-flash" },
    "quick":              { "model": "openrouter/z-ai/glm-5.3-flash" },
    "unspecified-low":    { "model": "openrouter/z-ai/glm-5.3-flash" },
    "unspecified-high":   { "model": "openrouter/z-ai/glm-5.3-flash", "reasoning": "high" },
    "writing":            { "model": "openrouter/z-ai/glm-5.3-flash" }
  },

  // Memory sidecars: Kibitzer (recall), reflection and facts extraction on GLM 5.3 Flash too
  "memory": {
    "reflection": { "category": "architect" },
    "facts":      { "model": "openrouter/z-ai/glm-5.3-flash" }
    // recall has no model field: it follows its category ("quick"), already on glm-5.3-flash.
  },
  "_migrations": [
    "2026-08-reasoning-unification"
  ]
}"#),
];

// legacy placeholder files (from older inits) that would shadow the
// opencode-derived omo config if left in place
const STALE_OMO_FILES: &[&str] = &[
    "omo/agent/auth.json",
    "omo/agent/models.json",
    "omo/agent/settings.json",
    "omo/omo.jsonc",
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

    for (rel, body) in OMO_EXAMPLES {
        let path = dir.join(rel);
        if path.exists() {
            continue;
        }
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if fs::write(&path, body).is_ok() {
            println!("example  {}", path.display());
        }
    }

    for rel in STALE_OMO_FILES {
        let path = dir.join(rel);
        if path.exists() {
            println!(
                "warning  {} still exists from an older init: omo syncs from the
           opencode config now, so this file shadows it - delete it unless
           you deliberately customized it",
                path.display()
            );
        }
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
    for (rel, _) in OMO_EXAMPLES {
        let path = dir.join(rel);
        if path.exists() {
            println!("  example  {} (copy without .example to omo/agent/ to customize omo)", path.display());
        }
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
