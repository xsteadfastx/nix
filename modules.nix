{ inputs, ... }: {
  base = import ./modules/base;
  coding-agent = inputs.coding-agent.nixosModules.coding-agent-raw;
  home-manager = import ./modules/home-manager;
  lix = import ./modules/lix;
  ssh = import ./modules/ssh;
  users = import ./modules/users;
  vm-variant = import ./modules/vm-variant;
}
