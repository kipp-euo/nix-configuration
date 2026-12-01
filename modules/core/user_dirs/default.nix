{ vars, ... }:
{
  home.preferXdgDirectories = true;

  # Keep only the directories we recognize.
  xdg.userDirs = {
    enable = true;

    setSessionVariables = true;
    createDirectories = true;

    documents = vars.documents_dir;
    download = vars.downloads_dir;

    music = vars.audio_dir;
    pictures = vars.images_dir;
    videos = vars.videos_dir;
  };

  # Applications that support explicit directory overrides.
  home.sessionVariables = {
    ANDROID_USER_HOME = "${vars.environment_dir}/.android";
    CARGO_HOME = "${vars.environment_dir}/.cargo";
    CLAUDE_CONFIG_DIR = "${vars.environment_dir}/.claude";
    CUDA_CACHE_PATH = "${vars.environment_dir}/.nv/ComputeCache";
    DOTNET_CLI_HOME = "${vars.environment_dir}/.dotnet";
    GRADLE_USER_HOME = "${vars.environment_dir}/.gradle";
    IPYTHONDIR = "${vars.environment_dir}/.ipython";
    JUPYTER_CONFIG_DIR = "${vars.environment_dir}/.jupyter";
    MAVEN_USER_HOME = "${vars.environment_dir}/.m2";
    MONO_REGISTRY_PATH = "${vars.environment_dir}/.mono/registry";
    NPM_CONFIG_CACHE = "${vars.environment_dir}/.npm";
    NPM_CONFIG_PREFIX = "${vars.environment_dir}/.npm";
    RENPY_PATH_TO_SAVES = "${vars.environment_dir}/.renpy";
    VSCODE_CLI_DATA_DIR = "${vars.environment_dir}/.vscode/cli";
    WINEPREFIX = "${vars.environment_dir}/.wine";
    __GL_SHADER_DISK_CACHE_PATH = "${vars.environment_dir}/.nv/GLCache";
  };

  # Binaries installed by Cargo and npm.
  home.sessionPath = [
    "${vars.environment_dir}/.cargo/bin"
    "${vars.environment_dir}/.npm/bin"
  ];
}
