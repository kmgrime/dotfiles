import Quickshell

ShellRoot {
    Variants {
        model: Quickshell.screens

        Bar {
            required property ShellScreen modelData
            screen: modelData
            launcherOpen: launcher.open
        }
    }

    Launcher {
        id: launcher
    }

    Osd {}
}
