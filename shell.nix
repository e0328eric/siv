with import <nixpkgs> { };

pkgs.mkShell {
  buildInputs = [ pkgs.fish ];
  shellHook = ''
    exec fish
  '';

  nativeBuildInputs = with pkgs; [
    sdl3
    sdl3-image
    pkg-config
  ];
}
