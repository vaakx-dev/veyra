import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd
import "../config"

Item {
    id: auth
    visible: false

    property string hostname: Quickshell.env("HOSTNAME") || "veyra"
    property string statusMessage: ""
    property bool statusError: false
    property bool authenticating: false
    property bool awaitingResponse: false
    property bool echoResponse: false
    property string pendingPassword: ""
    property bool rescueMode: Config.greeterSession === "ghostty"

    signal clearPasswordRequested()
    signal focusPasswordRequested()
    signal focusUsernameRequested()

    readonly property var sessions: [
        { id: "niri", label: "niri", command: [Config.greeterSession && Config.greeterSession !== "ghostty" ? Config.greeterSession : "niri-session"] },
        { id: "ghostty", label: "ghostty", command: ["ghostty"] }
    ]

    function currentSession() {
        return rescueMode ? sessions[1] : sessions[0]
    }

    function toggleRescueMode() {
        if (authenticating) return
        rescueMode = !rescueMode
    }

    function clearError() {
        if (statusError) {
            statusError = false
            statusMessage = ""
        }
    }

    function resetAuthState(clearPassword) {
        authenticating = false
        awaitingResponse = false
        echoResponse = false
        pendingPassword = ""
        if (clearPassword) {
            clearPasswordRequested()
        }
    }

    function cancelAuth(hasUsername) {
        if (authenticating || awaitingResponse) {
            Greetd.cancelSession()
        }
        resetAuthState(true)
        statusError = false
        statusMessage = ""
        if (hasUsername) {
            focusPasswordRequested()
        } else {
            focusUsernameRequested()
        }
    }

    function submitLogin(rawUsername, password) {
        const username = (rawUsername || "").trim()
        if (username.length === 0) {
            statusError = true
            statusMessage = "Enter a username."
            focusUsernameRequested()
            return
        }

        if (awaitingResponse) {
            clearPasswordRequested()
            awaitingResponse = false
            statusError = false
            statusMessage = "Verifying..."
            Greetd.respond(password)
            return
        }

        if (authenticating) return

        authenticating = true
        awaitingResponse = false
        echoResponse = false
        pendingPassword = password
        clearPasswordRequested()
        statusError = false
        statusMessage = "Authenticating " + username + "..."
        Greetd.createSession(username)
    }

    FileView {
        id: hostnameFile
        path: "/etc/hostname"
        onLoaded: {
            const raw = text().trim()
            if (raw.length > 0) {
                auth.hostname = raw
            }
        }
    }

    Connections {
        target: Greetd

        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (error) {
                auth.statusError = true
                auth.statusMessage = message && message.length > 0 ? message : "Authentication failed."
                auth.resetAuthState(true)
                auth.focusPasswordRequested()
                return
            }

            if (responseRequired) {
                if (auth.pendingPassword.length > 0) {
                    const secret = auth.pendingPassword
                    auth.pendingPassword = ""
                    Greetd.respond(secret)
                    return
                }
                auth.awaitingResponse = true
                auth.echoResponse = echoResponse
                auth.statusError = false
                auth.statusMessage = message && message.length > 0 ? message : "Enter password."
                auth.focusPasswordRequested()
                return
            }

            if (message && message.length > 0) {
                auth.statusError = false
                auth.statusMessage = message
            }
        }

        function onReadyToLaunch() {
            const session = auth.currentSession()
            auth.statusError = false
            auth.statusMessage = "Launching " + session.label + "..."
            auth.pendingPassword = ""
            Greetd.launch(session.command)
        }

        function onError(error) {
            auth.resetAuthState(true)
            auth.statusError = true
            auth.statusMessage = error ? String(error) : "Authentication failed. Try again."
            auth.focusPasswordRequested()
        }
    }
}
