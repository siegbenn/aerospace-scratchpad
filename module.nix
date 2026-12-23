# Runs the scratchpad with Home Manager's `programs.aerospace`, and adds its keys and
# window rules to that.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.aerospace-scratchpad;
  commands = import ./commands.nix;
  run = arguments: "exec-and-forget ${lib.getExe cfg.package} ${arguments}";

  workspaces = map toString (lib.range 1 9);
  directions = [
    "left"
    "down"
    "up"
    "right"
  ];

  # The same keys while the scratchpad is open, for its windows. AeroSpace's own
  # commands would act on the workspace behind it.
  openKeys = {
    s = "mode main"; # closes it
    t = run "take"; # tiles the window on this workspace
    f = run "fill";
    j = run "turn";
    minus = run "shrink";
    equal = run "grow";
    "0" = run "reset-size";
  }
  // lib.genAttrs workspaces commands.closeAndGo
  // lib.genAttrs' workspaces (n: lib.nameValuePair "shift-${n}" (run "take ${n}"))
  // lib.genAttrs directions (d: run "focus ${d}")
  // lib.genAttrs' directions (d: lib.nameValuePair "shift-${d}" (run "swap ${d}"));
in
{
  options.programs.aerospace-scratchpad = {
    enable = lib.mkEnableOption "the scratchpad for AeroSpace";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix { };
      defaultText = lib.literalMD "this repo's program";
      description = "The program.";
    };
    modifier = lib.mkOption {
      type = lib.types.str;
      example = "ctrl-alt-cmd";
      description = "What to hold for its keys.";
    };
    appWorkspaces = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        "com.spotify.client" = "S";
      };
      description = "Where apps start: identifiers and workspaces, or S for the scratchpad.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.aerospace.settings = {
      # Splitting needs this, and `layout horizontal vertical` can then turn one pair
      # without turning the groups around it.
      enable-normalization-opposite-orientation-for-nested-containers = false;

      # AeroSpace deletes empty workspaces, and crashes if it was still arranging one:
      # https://github.com/nikitabobko/AeroSpace/discussions/2409
      persistent-workspaces = workspaces ++ [ "S" ];

      # After your own, as AeroSpace uses the first that fits.
      on-window-detected = lib.mkAfter (
        # Those that start in the scratchpad float, so that nothing makes room for them.
        lib.mapAttrsToList (app: _: {
          "if" = "test %{app-bundle-id} = ${app}";
          run = "layout floating";
        }) (lib.filterAttrs (_: workspace: workspace == "S") cfg.appWorkspaces)
        ++ [
          {
            "if" = "test %{window-layout} = h_tiles";
            run = commands.splitRow;
          }
          {
            "if" = "test %{window-layout} = v_tiles";
            run = commands.splitColumn;
          }
        ]
      );

      mode.main.binding = {
        "${cfg.modifier}-s" = "true"; # opens it: the program hears of the key
        "${cfg.modifier}-shift-s" = "move-node-to-workspace S";
        "${cfg.modifier}-backtick" = run "floating"; # the next floating window
        # Last workspace and next one in use, both skipping the scratchpad's
        "${cfg.modifier}-tab" = run "back";
        "${cfg.modifier}-shift-tab" = run "next";
      }
      // lib.genAttrs' workspaces (n: lib.nameValuePair "${cfg.modifier}-shift-${n}" (commands.moveTo n));

      # Open, it is a mode of its own: the menu bar shows (S), and a few keys differ.
      mode.scratchpad.binding =
        lib.mapAttrs (_: lib.mkDefault) config.programs.aerospace.settings.mode.main.binding
        // lib.mapAttrs' (key: lib.nameValuePair "${cfg.modifier}-${key}") openKeys;

      # Never switched to: the program runs these. The first starts it, because what
      # AeroSpace starts gets the Accessibility permission that sizing windows needs.
      mode.start.binding = {
        a = run "run ${cfg.modifier}-s '${commands.split}' ${
          toString (lib.mapAttrsToList (app: workspace: "${app}=${workspace}") cfg.appWorkspaces)
        }";
        l = commands.look;
      };
    };

    # Opens and closes the scratchpad as windows and workspaces are selected.
    launchd.agents.aerospace-scratchpad = {
      enable = true;
      config = {
        ProgramArguments = [ (lib.getExe cfg.package) ];
        ProcessType = "Interactive";
        KeepAlive = true;
        RunAtLoad = true;
      };
    };
  };
}
