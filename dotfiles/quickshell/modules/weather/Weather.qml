import Quickshell
import Quickshell.Io
import QtQuick

Item {
    id: root

    readonly property var targetScreens: Quickshell.screens.filter(screen => screen.name === "HDMI-A-1")
    property bool loading: true
    property bool hasData: false
    property string errorMessage: ""
    property string temperature: "--"
    property string feelsLike: "--"
    property string windSpeed: "--"
    property string windDirection: ""
    property string humidity: "--"
    property string description: "Waiting for wttr.in"
    property string location: "Locating…"
    property int weatherCode: 113
    property bool isNight: false
    property real latitude: NaN
    property real longitude: NaN
    property date updatedAt: new Date()
    readonly property string weatherKind: kindForCode(weatherCode)
    readonly property string updatedLabel: hasData ? Qt.formatTime(updatedAt, "h:mm AP") : ""

    function kindForCode(code) {
        if ([200, 386, 389].indexOf(code) !== -1)
            return "storm";
        if ([392, 395].indexOf(code) !== -1)
            return "thunderSnow";
        if ([143, 248, 260].indexOf(code) !== -1)
            return "fog";
        if ([182, 317, 320, 350, 362, 365, 374, 377].indexOf(code) !== -1)
            return "sleet";
        if ([185, 281, 284, 311, 314].indexOf(code) !== -1)
            return "freezingRain";
        if ([179, 227, 230, 323, 326, 329, 332, 335, 338, 368, 371].indexOf(code) !== -1)
            return "snow";
        if ([176, 263, 266, 293, 296, 299, 302, 305, 308, 353, 356,
             359].indexOf(code) !== -1)
            return "rain";
        if (code === 116)
            return "partlyCloudy";
        if ([119, 122].indexOf(code) !== -1)
            return "cloudy";
        return "clear";
    }

    // Solar elevation (degrees) via the NOAA approximation. Positive = sun
    // above the horizon at (lat, lon) for the given instant; handles polar
    // day/night naturally.
    function solarElevationDeg(lat, lon, date) {
        const rad = Math.PI / 180;
        const n = date.getTime() / 86400000 + 2440587.5 - 2451545.0;
        const meanLon = (280.460 + 0.9856474 * n) % 360;
        const meanAnom = ((357.528 + 0.9856003 * n) % 360) * rad;
        const eclLon = (meanLon + 1.915 * Math.sin(meanAnom)
            + 0.020 * Math.sin(2 * meanAnom)) * rad;
        const obliq = (23.439 - 0.0000004 * n) * rad;
        const decl = Math.asin(Math.sin(obliq) * Math.sin(eclLon));
        const ra = Math.atan2(Math.cos(obliq) * Math.sin(eclLon),
            Math.cos(eclLon)) / rad;
        let eqTime = (meanLon - ra + 360) % 360;
        if (eqTime > 180)
            eqTime -= 360;
        const utcHours = date.getUTCHours() + date.getUTCMinutes() / 60
            + date.getUTCSeconds() / 3600;
        const solarNoon = 12 - eqTime * 4 / 60 - lon / 15;
        const hourAngle = (utcHours - solarNoon) * 15 * rad;
        const latR = lat * rad;
        const cosZenith = Math.sin(latR) * Math.sin(decl)
            + Math.cos(latR) * Math.cos(decl) * Math.cos(hourAngle);
        return Math.asin(Math.max(-1, Math.min(1, cosZenith))) / rad;
    }

    function nightAtCoords(lat, lon, date) {
        if (!Number.isFinite(lat) || !Number.isFinite(lon))
            return false;
        return solarElevationDeg(lat, lon, date) < 0;
    }

    function firstValue(list, fallback) {
        return list && list.length > 0 && list[0].value !== undefined
            ? String(list[0].value).trim()
            : fallback;
    }

    function applyPayload(payload) {
        if (!payload || payload.trim().length === 0)
            return;

        try {
            const data = JSON.parse(payload);
            if (!data.current_condition || data.current_condition.length === 0)
                throw new Error("missing current_condition");

            const current = data.current_condition[0];
            const area = data.nearest_area && data.nearest_area.length > 0
                ? data.nearest_area[0]
                : {};
            const areaName = firstValue(area.areaName, "Current location");
            const regionName = firstValue(area.region, "");
            const iconUrl = firstValue(current.weatherIconUrl, "");

            temperature = String(current.temp_F ?? "--");
            feelsLike = String(current.FeelsLikeF ?? "--");
            const windKmph = Number(current.windspeedKmph);
            windSpeed = current.windspeedMiles !== undefined && current.windspeedMiles !== ""
                ? String(current.windspeedMiles).trim()
                : (Number.isFinite(windKmph) ? String(Math.round(windKmph * 0.621371)) : "--");
            windDirection = String(current.winddir16Point ?? "");
            humidity = String(current.humidity ?? "--");
            description = firstValue(current.weatherDesc, "Current conditions");
            location = regionName && regionName !== areaName
                ? areaName + ", " + regionName
                : areaName;
            weatherCode = Number(current.weatherCode ?? 113);
            latitude = Number(area.latitude);
            longitude = Number(area.longitude);
            // Day/night from the sun cycle at the reported coordinates; the
            // icon-URL night marker is only a fallback (CDN symbol names
            // often lack it, e.g. wsymbol_0004_black_sky_and_moon).
            isNight = root.nightAtCoords(Number(area.latitude), Number(area.longitude), new Date())
                || iconUrl.indexOf("_night") !== -1 || iconUrl.indexOf("/night/") !== -1;
            updatedAt = new Date();
            hasData = true;
            loading = false;
            errorMessage = "";
        } catch (error) {
            console.warn("Weather: invalid wttr.in response:", error.message, "- trying Open-Meteo");
            root.startFallback();
        }
    }

    function compass(degrees) {
        const points = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"];
        return points[Math.round((((degrees % 360) + 360) % 360) / 22.5) % 16];
    }

    function wmoWeather(code) {
        if (code === 0)
            return [113, "Clear"];
        if (code === 1)
            return [113, "Mainly clear"];
        if (code === 2)
            return [116, "Partly cloudy"];
        if (code === 3)
            return [122, "Overcast"];
        if (code === 45 || code === 48)
            return [248, "Fog"];
        if (code >= 51 && code <= 55)
            return [266, "Drizzle"];
        if (code === 56 || code === 57)
            return [281, "Freezing drizzle"];
        if (code === 61)
            return [296, "Light rain"];
        if (code === 63)
            return [302, "Rain"];
        if (code === 65)
            return [308, "Heavy rain"];
        if (code === 66 || code === 67)
            return [314, "Freezing rain"];
        if (code === 71)
            return [326, "Light snow"];
        if (code === 73)
            return [332, "Snow"];
        if (code === 75)
            return [338, "Heavy snow"];
        if (code === 77)
            return [179, "Snow grains"];
        if (code >= 80 && code <= 82)
            return [356, "Rain showers"];
        if (code === 85 || code === 86)
            return [371, "Snow showers"];
        if (code === 95)
            return [386, "Thunderstorm"];
        if (code === 96 || code === 99)
            return [389, "Thunderstorm with hail"];
        return [113, "Current conditions"];
    }

    function startFallback() {
        if (Number.isFinite(latitude) && Number.isFinite(longitude))
            requestForecast();
        else if (!locationRequest.running)
            locationRequest.running = true;
    }

    function requestForecast() {
        if (forecastRequest.running)
            return;
        forecastRequest.command = [
            "curl", "--fail", "--silent", "--show-error", "--compressed",
            "--connect-timeout", "5", "--max-time", "12",
            "https://api.open-meteo.com/v1/forecast?latitude=" + latitude + "&longitude=" + longitude
                + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,wind_direction_10m"
                + "&temperature_unit=fahrenheit&wind_speed_unit=mph"
        ];
        forecastRequest.running = true;
    }

    function applyLocation(payload) {
        try {
            const data = JSON.parse(payload);
            const [lat, lon] = String(data.loc ?? "").split(",").map(Number);
            if (!Number.isFinite(lat) || !Number.isFinite(lon))
                throw new Error("missing loc");
            latitude = lat;
            longitude = lon;
            const city = data.city ?? "Current location";
            location = data.region && data.region !== city ? city + ", " + data.region : city;
            requestForecast();
        } catch (error) {
            fail("location lookup returned " + error.message);
        }
    }

    function applyForecast(payload) {
        try {
            const current = JSON.parse(payload).current;
            if (!current)
                throw new Error("missing current");
            const [code, text] = wmoWeather(Number(current.weather_code));
            temperature = String(Math.round(current.temperature_2m));
            feelsLike = String(Math.round(current.apparent_temperature));
            windSpeed = String(Math.round(current.wind_speed_10m));
            windDirection = compass(Number(current.wind_direction_10m));
            humidity = String(Math.round(current.relative_humidity_2m));
            description = text;
            weatherCode = code;
            isNight = nightAtCoords(latitude, longitude, new Date());
            updatedAt = new Date();
            hasData = true;
            loading = false;
            errorMessage = "";
        } catch (error) {
            fail("invalid Open-Meteo response: " + error.message);
        }
    }

    function fail(reason) {
        loading = false;
        errorMessage = hasData ? "Update delayed" : "Weather unavailable";
        console.warn("Weather:", reason);
    }

    Process {
        id: locationRequest
        command: [
            "curl", "--fail", "--silent", "--show-error",
            "--connect-timeout", "5", "--max-time", "12",
            "https://ipinfo.io/json"
        ]

        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    root.applyLocation(text);
            }
        }

        stderr: StdioCollector {}

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                root.fail("location lookup failed with exit code " + exitCode);
        }
    }

    Process {
        id: forecastRequest

        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    root.applyForecast(text);
            }
        }

        stderr: StdioCollector {}

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                root.fail("Open-Meteo request failed with exit code " + exitCode);
        }
    }

    Process {
        id: weatherRequest
        command: [
            "curl", "--fail", "--silent", "--show-error", "--compressed",
            "--connect-timeout", "5", "--max-time", "12",
            "https://wttr.in/?format=j1"
        ]
        running: true

        stdout: StdioCollector {
            onStreamFinished: root.applyPayload(text)
        }

        stderr: StdioCollector {}

        onStarted: {
            root.loading = !root.hasData;
            root.errorMessage = "";
        }

        onExited: (exitCode, exitStatus) => {
            root.loading = false;
            if (exitCode !== 0) {
                console.warn("Weather: wttr.in request failed with exit code", exitCode, "- trying Open-Meteo");
                root.startFallback();
            }
        }
    }

    Timer {
        interval: root.hasData ? 45 * 60 * 1000 : 2 * 60 * 1000
        running: true
        repeat: true
        onTriggered: {
            if (!weatherRequest.running)
                weatherRequest.running = true;
        }
    }

    Variants {
        model: root.targetScreens

        delegate: WeatherOverlay {
            required property var modelData
            screen: modelData
            weather: root
        }
    }
}
