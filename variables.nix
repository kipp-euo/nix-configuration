rec {
  # Change these
  username = "kipp";
  host = "pc";
  locale = "ru_RU.UTF-8";
  #

  home = "/home/${username}";

  config_dir = "${home}/nix-configuration";
  documents_dir = "${home}/Documents";
  downloads_dir = "${home}/Downloads";

  applications_dir = "${home}/Applications";
  environment_dir = "${applications_dir}/Environment";

  media_dir = "${home}/Media";
  audio_dir = "${media_dir}/Audio";
  images_dir = "${media_dir}/Images";
  videos_dir = "${media_dir}/Videos";

  hosts = { pc = "pcbg"; laptop = "laptop"; };
  hostname = hosts.${host};
}
