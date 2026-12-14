{
  config,
  pkgs,
  vars,
  ...
}:

let
  mangoHudConfig = config.hm.xdg.configFile."MangoHud/MangoHud.conf".source;

  mangoHudFont = "${pkgs.nerd-fonts.jetbrains-mono}/share/fonts/truetype/NerdFonts/JetBrainsMono/JetBrainsMonoNerdFont-Regular.ttf";
in
{
  services.flatpak.packages = [
    "org.vinegarhq.Sober"
    # "org.freedesktop.Platform.VulkanLayer.MangoHud//26.08"
  ];

  # services.flatpak.overrides.settings."org.vinegarhq.Sober" = {
  #   Context.filesystems = [
  #     "${mangoHudConfig}:ro"
  #     "${mangoHudFont}:ro"
  #     "${vars.documents_dir}/Benchmarks:create"
  #   ];
  #
  #   Environment = {
  #     MANGOHUD = "1";
  #     MANGOHUD_CONFIGFILE = toString mangoHudConfig;
  #   };
  # };
}
