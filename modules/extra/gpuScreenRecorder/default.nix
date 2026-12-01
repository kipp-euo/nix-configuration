{ pkgs, ... }:
{
  programs.gpu-screen-recorder = {
    enable = true;
    ui.enable = false;
    gtk.enable = true;
  };
  # environment.systemPackages = with pkgs; [
  #   gpu-screen-recorder-gtk
  # ];
}
