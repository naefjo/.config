#!/bin/bash

cd "$(dirname "$0")"

#setup nvim config
ln -s $PWD/nvim/ ~/.config/
ln -s $PWD/ghostty/ ~/.config/
ln -s $PWD/lazygit/ ~/.config/

# claude code: link single files so ~/.claude keeps its machine-local state
mkdir -p ~/.claude
for f in CLAUDE.md settings.json statusline-command.sh; do
  ln -s $PWD/claude/$f ~/.claude/$f
done

# sets up aliases and paths to my scripts
CURRENT_SHELL=$(basename $SHELL)
CURRENT_SHELL_RC="$HOME/.${CURRENT_SHELL}rc"
echo ${CURRENT_SHELL_RC}
! grep -q "shell-extensions.sh" "${CURRENT_SHELL_RC}" &&
  echo "source $PWD/shell/shell-extensions.sh" >>$CURRENT_SHELL_RC ||
  echo "Shell extensions already installed."
