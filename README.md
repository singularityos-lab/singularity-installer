# singularity-installer

The system installer and first-boot setup (OOBE) for [Sinty OS](https://github.com/singularityos-lab) and the Singularity Desktop Environment.

Run it in two modes:

- default: the installer, provisioning the Atom Loops layout (ESP + verified EROFS root + persistent `/var`) onto a target disk.
- `--oobe`: the first-boot setup, run once on a freshly provisioned machine to create the user, region, keyboard and hostname.

## Requirements

- [Meson](https://mesonbuild.com/) >= 0.59
- [Foundation](https://github.com/foundation-lang) SDK
- [sit](https://github.com/singularityos-lab/sit) and [libsinty](https://github.com/singularityos-lab/libsinty), found in `../libsinty-own`

## Build & Install

```sh
meson setup build
meson compile -C build
meson install -C build
```

`-Dfoundation_binary=PATH` installs a program that is already built.
`-Dlegacy_vala=true` builds the Vala sources kept in `legacy`.

## License

GPL-3.0-only - see [LICENSE](LICENSE).

## Use of Generative AI

Maintainers may use generative AI tools as assistants while working on singularity-installer. Non-trivial assisted commits disclose the tool, model, and scope of the work.

AI tools may assist with code comments, documentation, repetitive code, and issue triage. Maintainers make project decisions and review every assisted change before it is merged.

Use these trailers for non-trivial assisted commits:

```plain
Assisted-by: <tool>:<model-version>
AI-Scope: <what the tool generated and the prompt or a short prompt summary>
```

Single-line completions, renames, and formatting changes do not need trailers.

Coding agents must also follow [AGENTS.md](AGENTS.md) before changing files,
creating commits, or opening pull requests.
