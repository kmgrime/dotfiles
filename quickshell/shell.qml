import Quickshell

ShellRoot {
    Variants {
        model: Quickshell.screens

        Bar {
            required property ShellScreen modelData
            screen: modelData
            launcherOpen: launcher.open
            sniBackdrop: sniMenu
        }
    }

    Launcher {
        id: launcher
    }

    Osd {}

    Notifications {}

    SniMenuBackdrop {
        id: sniMenu
    }
}
