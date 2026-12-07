# Setup the PATH for pyenv binaries and shims
export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
eval "$(/opt/homebrew/bin/brew shellenv 2> /dev/null)"
type -a pyenv > /dev/null && eval "$(pyenv init --path)"
export PATH="/Users/tim/code/merlin/ris-mvp/.venv/bin:/Users/tim/.local/share/mise/installs/node/22/bin:/Users/tim/.local/share/mise/shims:/Users/tim/.bun/bin:/opt/homebrew/share/google-cloud-sdk/bin:/opt/homebrew/opt/postgresql@15/bin:/opt/homebrew/opt/openjdk/bin:./bin:./node_modules/.bin:/Users/tim/.local/bin:/Users/tim/.pyenv/plugins/pyenv-virtualenv/shims:/Users/tim/.pyenv/shims:/Users/tim/.rbenv/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/Users/tim/.pyenv/bin:/usr/local/bin:/System/Cryptexes/App/usr/bin:/usr/bin:/bin:/usr/sbin:/sbin:/var/run/com.apple.security.cryptexd/codex.system/bootstrap/usr/local/bin:/var/run/com.apple.security.cryptexd/codex.system/bootstrap/usr/bin:/var/run/com.apple.security.cryptexd/codex.system/bootstrap/usr/appleinternal/bin:/pkg/env/global/bin:/Library/Apple/usr/bin:/Library/TeX/texbin:/Users/tim/.bun/bin:/opt/homebrew/share/google-cloud-sdk/bin:/Users/tim/.atuin/bin:/opt/homebrew/opt/postgresql@15/bin:/Users/tim/Library/pnpm:/opt/homebrew/opt/openjdk/bin:/Users/tim/.deno/bin:./bin:./node_modules/.bin:/Users/tim/.local/bin:/Users/tim/.pyenv/plugins/pyenv-virtualenv/shims:/Users/tim/.rbenv/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/Users/tim/.pyenv/bin:/Users/tim/.cargo/bin:/Applications/Ghostty.app/Contents/MacOS:/usr/local/sbin:/Users/tim/.lmstudio/bin:/usr/local/sbin:/Users/tim/.lmstudio/bin:/Users/tim/.vector/bin"


# Added by Antigravity CLI installer
export PATH="/Users/tim/.local/bin:$PATH"
