{...}: {
  perSystem = {
    pkgs,
    lib,
    system,
    ...
  }: let
    sources = builtins.fromJSON (builtins.readFile ./sources.json);
    repo = "pingdotgg/t3code";

    channelMeta = {
      stable = {
        desktopPname = "t3code";
        cliPname = "t3";
        desktopFileName = "t3code";
        desktopName = null;
        iconName = null;
        darwinBundleName = "T3 Code (Beta)";
      };
      nightly = {
        desktopPname = "t3code-nightly";
        cliPname = "t3-nightly";
        desktopFileName = "t3code-nightly";
        desktopName = "T3 Code (Nightly)";
        iconName = "t3code-nightly";
        darwinBundleName = "T3 Code (Nightly)";
      };
    };

    mkMeta = description: mainProgram: {
      inherit description mainProgram;
      homepage = "https://github.com/${repo}";
      license = lib.licenses.mit;
      platforms = [system];
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    };

    mkLinuxDesktop = channel: let
      metaCfg = channelMeta.${channel};
      channelData = sources.${channel};
      info = channelData.desktop.${system};
      version = channelData.version;
      pname = metaCfg.desktopPname;
      desktopPath = "$out/share/applications/${metaCfg.desktopFileName}.desktop";
      foreignArch =
        if system == "x86_64-linux"
        then "arm64"
        else "x64";

      src = pkgs.fetchurl {
        inherit (info) url hash;
      };

      appimageContents = pkgs.appimageTools.extract {
        inherit version src;
        pname = "${pname}-contents";
      };

      electronLibs = with pkgs; [
        alsa-lib
        at-spi2-atk
        at-spi2-core
        atk
        cairo
        cups
        dbus
        expat
        gdk-pixbuf
        glib
        gtk3
        libGL
        libdrm
        libgbm
        libsecret # resources/browser-secret/t3-browser-secret links this directly
        libxkbcommon
        libxshmfence
        nspr
        nss
        pango
        stdenv.cc.cc
        systemdLibs
        vulkan-loader
        libx11
        libxcomposite
        libxdamage
        libxext
        libxfixes
        libxrandr
        libxcb
        libxkbfile
      ];
    in
      pkgs.stdenv.mkDerivation {
        inherit pname version;
        dontUnpack = true;
        dontConfigure = true;
        dontBuild = true;
        dontStrip = true;
        dontWrapGApps = true;

        nativeBuildInputs = with pkgs; [
          autoPatchelfHook
          makeWrapper
          wrapGAppsHook3
        ];

        buildInputs = electronLibs;

        # Chromium and bundled ANGLE load these with dlopen, so autoPatchelfHook
        # cannot discover them from DT_NEEDED. Runpaths are not transitive, so
        # appendRunpaths applies to all ELF files instead of executables only.
        appendRunpaths = map (pkg: "${lib.getLib pkg}/lib") (
          with pkgs; [
            libGL
            libnotify
            libpulseaudio
            libsecret
            pciutils
            vulkan-loader
          ]
        );

        autoPatchelfIgnoreMissingDeps = [
          "libc.musl-x86_64.so.1"
          "libc.musl-aarch64.so.1"
        ];

        installPhase = ''
          runHook preInstall

          appdir="$out/libexec/${pname}"
          mkdir -p "$appdir" "$out/share/icons"
          cp -R ${appimageContents}/. "$appdir/"
          chmod -R u+w "$appdir"

          rm -rf \
            "$appdir/.DirIcon" \
            "$appdir/AppRun" \
            "$appdir/t3code.png" \
            "$appdir/usr" \
            "$appdir"/resources/app.asar.unpacked/node_modules/*/*-linux-${foreignArch} \
            "$appdir"/resources/app.asar.unpacked/node_modules/*/*-linux-*-musl \
            "$appdir"/resources/app.asar.unpacked/node_modules/@koromix/koffi-linux-*/musl_* \
            "$appdir"/resources/app.asar.unpacked/node_modules/node-pty/prebuilds/linux-${foreignArch}

          install -Dm444 ${appimageContents}/t3code.desktop ${desktopPath}
          cp -R ${appimageContents}/usr/share/icons/hicolor "$out/share/icons/hicolor"
          chmod -R u+w "$out/share/icons/hicolor"

          grep -q '^Exec=' ${desktopPath}
          sed -i 's/^Exec=.*/Exec=t3code %U/' ${desktopPath}

          ${lib.optionalString (metaCfg.desktopName != null) ''
            if grep -q '^Name=' ${desktopPath}; then
              sed -i '0,/^Name=.*/s//Name=${metaCfg.desktopName}/' ${desktopPath}
            fi
          ''}

          ${lib.optionalString (metaCfg.iconName != null) ''
            if grep -q '^Icon=' ${desktopPath}; then
              sed -i 's/^Icon=.*/Icon=${metaCfg.iconName}/' ${desktopPath}
            fi

            find "$out/share/icons/hicolor" -type f -name 't3code.png' \
              -exec sh -c 'for icon do mv "$icon" "$(dirname "$icon")/${metaCfg.iconName}.png"; done' sh {} +
          ''}

          if [ -e "$appdir/libvulkan.so.1" ]; then
            rm "$appdir/libvulkan.so.1"
            ln -s "${lib.getLib pkgs.vulkan-loader}/lib/libvulkan.so.1" "$appdir/libvulkan.so.1"
          fi

          runHook postInstall
        '';

        postFixup = ''
          # Pass Electron/Chrome deps to child processes (for headless Chrome downloads)
          # and enable native Wayland flags when NIXOS_OZONE_WL is set.
          makeWrapper "$out/libexec/${pname}/t3code" "$out/bin/t3code" \
            "''${gappsWrapperArgs[@]}" \
            --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath electronLibs}" \
            --set T3CODE_DISABLE_AUTO_UPDATE 1 \
            --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}"

          makeWrapper "$out/libexec/${pname}/t3code" "$out/bin/t3" \
            --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath electronLibs}" \
            --set ELECTRON_RUN_AS_NODE 1 \
            --add-flag "$out/libexec/${pname}/resources/app.asar/apps/server/dist/bin.mjs"
        '';

        meta = mkMeta "T3 Code desktop app and headless server (${channel})" "t3code";
      };

    mkLinuxAppImage = channel: let
      metaCfg = channelMeta.${channel};
      channelData = sources.${channel};
      info = channelData.desktop.${system};
      version = channelData.version;
      src = pkgs.fetchurl {
        inherit (info) url hash;
      };
    in
      pkgs.appimageTools.wrapType2 {
        pname = "${metaCfg.desktopPname}-appimage";
        inherit version src;
        meta = mkMeta "T3 Code unmodified upstream AppImage (${channel})" "${metaCfg.desktopPname}-appimage";
      };

    mkDarwinDesktop = channel: let
      metaCfg = channelMeta.${channel};
      channelData = sources.${channel};
      info = channelData.desktop.${system};
      version = channelData.version;
      pname = metaCfg.desktopPname;
      appName = "${metaCfg.darwinBundleName}.app";
      executable = metaCfg.darwinBundleName;
      src = pkgs.fetchurl {
        inherit (info) url hash;
      };
    in
      pkgs.stdenvNoCC.mkDerivation {
        inherit pname version src;
        dontFixup = true;

        nativeBuildInputs = [
          pkgs.makeBinaryWrapper
          pkgs.unzip
        ];

        unpackPhase = ''
          runHook preUnpack
          unzip -q "$src"
          runHook postUnpack
        '';

        installPhase = ''
          runHook preInstall

          mkdir -p "$out/Applications" "$out/bin"
          cp -R "${appName}" "$out/Applications/"

          # Keep the upstream .app bundle byte-for-byte signed so macOS does not SIGKILL it.
          makeWrapper \
            "$out/Applications/${appName}/Contents/MacOS/${executable}" \
            "$out/bin/t3code" \
            --set T3CODE_DISABLE_AUTO_UPDATE 1

          makeWrapper \
            "$out/Applications/${appName}/Contents/MacOS/${executable}" \
            "$out/bin/t3" \
            --set ELECTRON_RUN_AS_NODE 1 \
            --add-flag "$out/Applications/${appName}/Contents/Resources/app.asar/apps/server/dist/bin.mjs"

          runHook postInstall
        '';

        meta = mkMeta "T3 Code desktop app and headless server (${channel})" "t3code";
      };

    mkCli = channel: let
      metaCfg = channelMeta.${channel};
      channelData = sources.${channel};
      info = channelData.cli.${system};
      version = channelData.version;
      pname = metaCfg.cliPname;
      isLinux = pkgs.stdenv.hostPlatform.isLinux;
      src = pkgs.fetchurl {
        inherit (info) url hash;
      };
    in
      pkgs.stdenv.mkDerivation {
        inherit pname version src;
        # Single-executable Node/Bun bundle: stripping corrupts the embedded payload.
        dontStrip = true;
        dontConfigure = true;
        dontBuild = true;
        dontFixup = !isLinux;

        nativeBuildInputs =
          [pkgs.makeWrapper]
          ++ lib.optionals isLinux [pkgs.autoPatchelfHook];

        buildInputs = lib.optionals isLinux [
          pkgs.stdenv.cc.cc.lib
          pkgs.vulkan-loader
          pkgs.zlib
        ];

        autoPatchelfIgnoreMissingDeps = lib.optionals isLinux [
          "libc.musl-x86_64.so.1"
          "libc.musl-aarch64.so.1"
        ];

        installPhase = ''
          runHook preInstall

          dir="$out/libexec/${pname}"
          mkdir -p "$dir" "$out/bin"
          cp -R . "$dir/"
          chmod +x "$dir/t3"

          ${lib.optionalString isLinux ''
            # Remove foreign/musl native prebuilds that fail or bloat autoPatchelf.
            rm -rf \
              "$dir"/node_modules/*/*-linux-*-musl \
              "$dir"/node_modules/@koromix/koffi-linux-*/musl_*
          ''}

          makeWrapper "$dir/t3" "$out/bin/t3" \
            --set T3CODE_DISABLE_AUTO_UPDATE 1

          runHook postInstall
        '';

        meta = mkMeta "T3 Code standalone headless CLI (${channel})" "t3";
      };

    mkDesktop = channel:
      if pkgs.stdenv.hostPlatform.isLinux
      then mkLinuxDesktop channel
      else if pkgs.stdenv.hostPlatform.isDarwin
      then mkDarwinDesktop channel
      else throw "Unsupported system: ${system}";

    mkApp = package: program: description: {
      type = "app";
      program = "${package}/bin/${program}";
      meta = {inherit description;};
    };

    stableDesktop = mkDesktop "stable";
    nightlyDesktop = mkDesktop "nightly";
    stableCli = mkCli "stable";
    nightlyCli = mkCli "nightly";
  in {
    packages =
      {
        default = stableDesktop;
        t3code = stableDesktop;
        t3code-nightly = nightlyDesktop;
        t3 = stableCli;
        t3-nightly = nightlyCli;
      }
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        t3code-appimage = mkLinuxAppImage "stable";
        t3code-nightly-appimage = mkLinuxAppImage "nightly";
      };

    apps = {
      default = mkApp stableDesktop "t3code" "Run T3 Code";
      t3code = mkApp stableDesktop "t3code" "Run T3 Code";
      t3code-nightly = mkApp nightlyDesktop "t3code" "Run T3 Code Nightly";
      t3-code = mkApp stableDesktop "t3code" "Run T3 Code";
      t3-code-nightly = mkApp nightlyDesktop "t3code" "Run T3 Code Nightly";
      t3 = mkApp stableCli "t3" "Run the T3 Code standalone headless CLI";
      t3-nightly = mkApp nightlyCli "t3" "Run the T3 Code Nightly standalone headless CLI";
      t3-desktop-cli = mkApp stableDesktop "t3" "Run the T3 Code Electron-bundled CLI";
      t3-desktop-cli-nightly = mkApp nightlyDesktop "t3" "Run the T3 Code Nightly Electron-bundled CLI";
    };
  };
}
