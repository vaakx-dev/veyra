pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../config"

Item {
    id: weather
    visible: false
    readonly property string location: Config.nested("weather", "location", "")
    readonly property var place: {
        try { return location ? JSON.parse(location) : null }
        catch (_) { return null }
    }
    property var forecast: null
    readonly property var current: forecast?.current ?? null
    readonly property var daily: forecast?.daily ?? null
    property var matches: []
    property string error: ""
    property string searchError: ""
    readonly property bool busy: lookup.running || save.running
    readonly property bool loading: fetch.running
    readonly property string unit: Config.nested("region","unit","°C")
    function degrees(c) { return Math.round(unit==="°F" ? c*1.8+32 : c) }
    readonly property string temperature: current ? degrees(current.temperature_2m) + unit
        : !place ? "Set city" : loading ? "Loading" : "Offline"

    function condition(code) {
        if (code === 0) return "Clear"
        if (code <= 2) return "Partly cloudy"
        if (code === 3) return "Overcast"
        if (code <= 48) return "Fog"
        if (code <= 57) return "Drizzle"
        if (code <= 67) return "Rain"
        if (code <= 77 || code === 85 || code === 86) return "Snow"
        if (code <= 82) return "Showers"
        return "Thunderstorms"
    }
    function search(query) {
        if (!query.trim() || busy) return
        matches = []
        searchError = ""
        lookup.url = "https://geocoding-api.open-meteo.com/v1/search?count=5&name=" + encodeURIComponent(query.trim())
        lookup.running = true
    }
    function choose(city) {
        if (busy) return
        save.command = [Config.cliPath, "config", "set", "weather.location",
            city ? JSON.stringify({name: city.name, latitude: city.latitude, longitude: city.longitude}) : ""]
        save.running = true
    }
    function refresh() {
        if (!place || fetch.running) return
        fetch.sourceLocation = location
        fetch.url = "https://api.open-meteo.com/v1/forecast?latitude=" + Number(place.latitude)
            + "&longitude=" + Number(place.longitude)
            + "&current=temperature_2m,weather_code,is_day,apparent_temperature,wind_speed_10m"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&forecast_days=5&timezone=auto"
        fetch.running = true
    }
    onLocationChanged: {
        forecast = null
        error = ""
        Qt.callLater(refresh)
    }
    Timer {
        interval: 900000
        repeat: true
        running: !!weather.place
        onTriggered: weather.refresh()
    }
    component Request: Process {
        id: request
        property string url
        signal received(var result)
        command: ["curl", "-q", "-fs", "--max-time", "12", url]
        stdout: StdioCollector {
            onStreamFinished: {
                let data = null
                try { data = JSON.parse(text) } catch (_) {}
                request.received(data)
            }
        }
    }
    Request {
        id: fetch
        property string sourceLocation
        onReceived: data => {
            if (sourceLocation !== weather.location) {
                Qt.callLater(weather.refresh)
                return
            }
            if (data?.current?.temperature_2m != null && data.daily?.time?.length) {
                weather.forecast = data
                weather.error = ""
            } else weather.error = weather.current ? "Showing last update" : "Forecast unavailable"
        }
    }
    Request {
        id: lookup
        onReceived: data => {
            weather.matches = data?.results || []
            weather.searchError = !data ? "Search unavailable" : weather.matches.length ? "" : "No cities found"
        }
    }
    signal saved()
    Process {
        id: save
        onExited: code => {
            if (code === 0) {
                Config.reload()
                weather.saved()
            } else weather.searchError = "Couldn’t save city"
        }
    }
}
