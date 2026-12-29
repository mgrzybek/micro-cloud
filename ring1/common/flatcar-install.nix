{
    pkgs ? import <nixpkgs> {},
}:

let
	# Pinned commit: flatcar-install from the main branch moves and invalidates the hash
	scriptUrl = "https://raw.githubusercontent.com/flatcar/init/9769ae004ca1e135715ee8aa0cb18d975c426755/bin/flatcar-install";
	scriptHash = "sha256-+tCVRos/hTfxUkCdfIUi9m0SYGIMm3EjM0U/LeOnj28=";

	# This is the artifact downloaded from Github
	flatcarScriptSrc = pkgs.fetchurl {
		url = scriptUrl;
		hash = scriptHash;
	};

	# This is the real script, installed in the output
	flatcarInstallScript = pkgs.runCommand "flatcar-install" { } ''
		install -m 0755 ${flatcarScriptSrc} $out
	'';
	flatcarWrapper = pkgs.writeShellScriptBin "flatcar-install.sh" ''
		${pkgs.bash}/bin/bash ${flatcarInstallScript} $@
	'';
in {
	image = pkgs.dockerTools.buildImage {
		name = "flatcar-install";
		tag = "latest";

		copyToRoot = pkgs.buildEnv {
			name = "binaries";
			paths = [
				flatcarWrapper
				pkgs.bash
				pkgs.btrfs-progs
				pkgs.bzip2
				pkgs.coreutils
				pkgs.efibootmgr
				pkgs.gawk
				pkgs.gnused
				pkgs.gnugrep
				pkgs.gnupg
				pkgs.lvm2
				pkgs.systemdMinimal
				pkgs.udev
				pkgs.util-linux
				pkgs.wget
				pkgs.yq-go
			];
			pathsToLink = [ "/bin" ];
		};

		config = {
			Cmd = [
				"${flatcarInstallScript}"
			];
		};
	};
}
