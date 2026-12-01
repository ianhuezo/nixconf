{ pkgs }:

{
  pi-coding-agent = pkgs.callPackage ./pi-coding-agent { };
  oh-my-pi = pkgs.callPackage ./oh-my-pi { };
}
