"""Build unprivileged entry points from the reviewed Mole release, before signing."""
import pathlib
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
if (root / ".bundled_version").read_text().strip().lower() != "v1.77.0":
    sys.exit("Review cleanup scope before changing the bundled Mole V1.77.0 baseline.")
source = (root / "bin/clean.sh").read_text()


def replace_block(text, start, end, body):
    if text.count(start) != 1 or text.count(end) != 1:
        sys.exit("Unexpected Mole cleanup structure. Refusing to broaden the scan.")
    a = text.index(start) + len(start)
    b = text.index(end, a)
    return text[:a] + body + text[b:]


def write(name, body):
    path = root / "bin" / name
    path.write_text(body)
    subprocess.run(["/bin/bash", "-n", path], check=True)
    path.chmod(0o755)


# Never inherit an unrelated cached sudo session. Keep upstream preview, whitelist,
# identity guards, cancellation, logging and execution on exactly the same code path.
user = replace_block(source, '    echo -e "${PURPLE_BOLD}Clean Your Mac${NC}"\n',
                     "\n}\n\nperform_cleanup() {", "    SYSTEM_CLEAN=false\n")
write("clean-user.sh", user)
preflight = """    # Pre-check TCC permissions to avoid mid-run prompts.
    if [[ -z "$EXTERNAL_VOLUME_TARGET" ]]; then
        check_tcc_permissions
        start_legacy_analyzer_cache_sweep
    fi
"""
if user.count(preflight) != 1:
    sys.exit("Unexpected permission preflight in the bundled cleanup.")
limited = user.replace(preflight, "")
limited = replace_block(limited, "    run_clean_sections() {\n", "    }\n    run_clean_sections ||", """
        start_section "用户日志"
        _run_cleanup_step _clean_user_log_directory "$HOME/Library/Logs" "User app logs" || return $?
        _run_cleanup_step _clean_user_log_directory "$HOME/Library/DiagnosticReports" "Diagnostic reports" || return $?
        end_section
        start_section "Chrome 缓存"
        local chrome_state=0
        is_google_chrome_running || chrome_state=$?
        if [[ $chrome_state -eq 1 && ! -L "$HOME/Library" &&
              ! -L "$HOME/Library/Application Support" &&
              ! -L "$HOME/Library/Application Support/Google" &&
              ! -L "$HOME/Library/Application Support/Google/Chrome" ]]; then
            _run_cleanup_step _clean_chrome_profile_caches_guarded || return $?
        fi
        end_section
        start_section "开发工具"
        _run_cleanup_step clean_clang_module_cache || return $?
        end_section
""")
write("clean-scoped.sh", limited)
