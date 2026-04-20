{ pkgs ? import <nixpkgs> {config.allowUnfree = true;} }:pkgs.mkShell {
  packages = with pkgs; [
    gh
    go-task
    kubectl
    talosctl
    terraform
    tflint
  ];

  shellHook = ''
    alias k=kubectl
    alias kaf="kubectl apply -f"
    alias kak="kubectl apply -k"

    export $(cat .env | xargs)
  '';
}
