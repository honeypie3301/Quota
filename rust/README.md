# Quota (Rust)

Blazingly fast Windows desktop and CLI disk space analyzer built in Rust with a colorful squarified treemap, parallel directory enumeration, large-file cleanup, and 3-stage parallel duplicate detection.

## One-Click Build (`build_quota.bat`)

Run `build_quota.bat` on Windows. It automatically:
- Regenerates any deleted source or icon file (`Cargo.toml`, `build.rs`, `src/*.rs`, `assets/*`) if missing.
- Installs Rust (`rustup`) and Visual Studio C++ Build Tools if not already present.
- Compiles `target/release/quota.exe` with release optimization and symbol stripping.
- Copies `quota.exe` directly into your Windows `Downloads` folder.

## CLI Usage

```powershell
# Analyze a drive or folder and print the largest directories and files
.\quota.exe "C:\" --top 25

# Find duplicate files larger than 10 MB
.\quota.exe "D:\Media" --duplicates --min-mb 10
```

Launch without arguments to open the desktop interface.
