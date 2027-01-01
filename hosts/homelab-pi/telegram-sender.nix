{ pkgs }:
pkgs.writeScriptBin "homelab-telegram-send" ''
  #!${pkgs.python3}/bin/python3
  ${builtins.readFile ./telegram-send.py}
''
