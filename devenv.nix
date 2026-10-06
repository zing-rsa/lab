{ pkgs, lib, config, inputs, ... }:

{
  # https://devenv.sh/basics/
  env.AWS_PROFILE = "zing";
  env.BAO_ADDR = "http://localhost:8200";

  # https://devenv.sh/packages/
  packages = [ pkgs.git pkgs.terraform ];

  # https://devenv.sh/languages/
  # languages.rust.enable = true;

  # https://devenv.sh/processes/
  processes = {
    pf = {
      exec = "ssh -J root@\${LAB_BSTN_IP} -L 6443:127.0.0.1:6443 -N root@10.0.1.10";
      ready = {
        initial_delay = 5;
        period = 1;
        probe_timeout = 3;
        success_threshold = 1;
        exec = "kubectl get pods -n dev";
      };
    };
    pf_bao = {
      exec = "kubectl -n openbao port-forward svc/openbao 8200:8200";
      after = [ "devenv:processes:pf" ];
    };
    pf_db_dev = {
      exec = "kubectl -n dev port-forward svc/pg-rw 5432:5432";
      after = [ "devenv:processes:pf" ];
    };
    pf_db_prod = {
      exec = "kubectl -n prod port-forward svc/pg-rw 5432:5432";
      after = [ "devenv:processes:pf" ];
    };
  };

  # https://devenv.sh/services/
  # services.postgres.enable = true;

  # https://devenv.sh/scripts/
  # scripts.hello.exec = ''
  #   echo hello from $GREET
  # '';

  # https://devenv.sh/basics/
  enterShell = ''
    export KUBECONFIG="$HOME/.kube/zing-lab"
    
    echo "Welcome to the lab devenv!"
  '';

  # https://devenv.sh/tasks/
  # tasks = {
  #   "myproj:setup".exec = "mytool build";
  #   "devenv:enterShell".after = [ "myproj:setup" ];
  # };

  # https://devenv.sh/tests/
  # enterTest = ''
  #   echo "Running tests"
  #   git --version | grep --color=auto "${pkgs.git.version}"
  # '';

  # https://devenv.sh/git-hooks/
  # git-hooks.hooks.shellcheck.enable = true;

  # See full reference at https://devenv.sh/reference/options/
}
