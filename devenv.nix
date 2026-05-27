{ pkgs, lib, config, inputs, ... }:{

  cachix.enable = false;

  env = {
    LD_LIBRARY_PATH = "${config.devenv.profile}/lib";
  };

  env.RUBOCOP_CACHE_ROOT = "${config.devenv.state}/rubocop_cache";
  env.GEM_SPEC_CACHE = "${config.devenv.state}/gem_specs";

  packages = with pkgs; [
    git
    libyaml
    sqlite-interactive
    bashInteractive
    openssl
    curl
    libxml2
    libxslt
    libffi
    docker
  ];

  languages.ruby.enable = true;
  languages.ruby.versionFile = ./.ruby-version;
}
