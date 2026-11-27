# shellcheck shell=bash
# Sourced by ~/.profile and ~/.bashrc, and through BASH_ENV by every other bash. Prints nothing.
export NVM_DIR="$HOME/.nvm"
if [ -s "$NVM_DIR/nvm.sh" ]; then
  case ":$PATH:" in
    *":$NVM_DIR/versions/node/"*)
      # A parent shell chose the Node version. The first call of nvm loads the real nvm.
      command -v nvm >/dev/null 2>&1 || nvm() { unset -f nvm; . "$NVM_DIR/nvm.sh" --no-use; nvm "$@"; }
      ;;
    *)
      # No Node version of nvm is on the PATH yet. Load nvm and use the default version.
      . "$NVM_DIR/nvm.sh" --no-use
      nvm use --silent default >/dev/null 2>&1 || true
      ;;
  esac
fi
