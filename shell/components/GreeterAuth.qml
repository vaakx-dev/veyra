import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd
import "../config"

Item {
    id: auth
    visible: false

    property var users: []
    property string selectedUser: ""
    property bool usersLoaded: false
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

    function parsePasswd(raw) {
        const result = []
        if (!raw) return result
        const lines = raw.split("\n")
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim()
            if (line.length === 0) continue
            const parts = line.split(":")
            if (parts.length < 7) continue
            const name = parts[0].trim()
            const uid = parseInt(parts[2], 10)
            const gecos = (parts[4] || "").split(",")[0].trim()
            const shellPath = (parts[6] || "").trim()
            if (name.length === 0 || name === "greeter" || name === "nobody") continue
            if (isNaN(uid) || uid < 1000 || uid >= 65534) continue
            if (shellPath.length === 0) continue
            if (shellPath.indexOf("nologin") !== -1 || shellPath.indexOf("false") !== -1) continue
            result.push({
                username: name,
                displayName: gecos.length > 0 ? gecos : name
            })
        }
        return result
    }

    function selectUser(username) {
        if (authenticating) return
        selectedUser = username
        clearError()
        focusPasswordRequested()
    }

    function resolveSessionCommand() {
        if (rescueMode) {
            return ["ghostty"]
        }
        const configured = (Config.greeterSession || "").trim()
        const target = (configured.length === 0 || configured === "niri" || configured === "ghostty")
            ? "niri-session"
            : configured
        return [target]
    }

    function currentSession() {
        return {
            id: rescueMode ? "ghostty" : "niri",
            label: rescueMode ? "ghostty" : "niri",
            command: resolveSessionCommand()
        }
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
        id: passwdFile
        path: "/etc/passwd"
        onLoaded: {
            const found = auth.parsePasswd(text())
            auth.users = found
            auth.usersLoaded = true
            if (found.length > 0) {
                auth.selectedUser = found[0].username
                auth.focusPasswordRequested()
            } else {
                auth.selectedUser = ""
                auth.focusUsernameRequested()
            }
        }
        onLoadFailed: function(error) {
            auth.users = []
            auth.selectedUser = ""
            auth.usersLoaded = true
            auth.focusUsernameRequested()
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
