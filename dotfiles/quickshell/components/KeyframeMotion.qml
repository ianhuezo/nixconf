import QtQuick

NumberAnimation {
    id: root
    property var spec: swing
    property real t: 0
    property real speed: 1
    property real amplitude: 1
    readonly property var swing: ({ duration: 900, rotation: [[0, 0], [0.2222, -15, "outQuad"], [0.5, 0, "inOutQuad"], [0.7222, 15, "outQuad"], [1, 0, "inOutQuad"]] })
    readonly property var hop: ({ duration: 450, origin: "bottom", y: [[0, 0], [0.45, -3, "outQuad"], [0.9, 0, "inQuad"], [1, 0]] })
    readonly property var curves: ({
        linear: x => x,
        inQuad: x => x * x,
        outQuad: x => x * (2 - x),
        inOutQuad: x => x < 0.5 ? 2 * x * x : 1 - 2 * (1 - x) * (1 - x),
        inOutSine: x => (1 - Math.cos(Math.PI * x)) / 2,
        outBack: x => 1 + 2.70158 * Math.pow(x - 1, 3) + 1.70158 * Math.pow(x - 1, 2)
    })
    readonly property var tracks: spec.tracks ?? spec
    readonly property real angle: sample(tracks.rotation, 0, t)
    readonly property real dx: sample(tracks.x, 0, t)
    readonly property real dy: sample(tracks.y, 0, t)
    readonly property real zoom: sample(tracks.scale, 1, t)
    readonly property real squash: sample(tracks.scaleX, 1, t)
    readonly property real stretch: sample(tracks.scaleY, 1, t)
    readonly property real fade: sample(tracks.opacity, 1, t)
    target: root
    property: "t"
    from: 0
    to: 1
    duration: (spec.duration ?? 900) / speed
    loops: spec.loops < 0 ? Animation.Infinite : spec.loops ?? 1
    onStopped: t = 0

    function sample(keys, rest, t) {
        if (!keys?.length)
            return rest;
        const i = keys.findIndex(k => k[0] >= t);
        const b = keys[i < 0 ? keys.length - 1 : i];
        const a = keys[Math.max(i - 1, 0)];
        const value = i <= 0 ? b[1] : a[1] + (b[1] - a[1]) * (curves[b[2] ?? spec.easing] ?? curves.inOutQuad)((t - a[0]) / (b[0] - a[0]));
        return rest + (value - rest) * amplitude;
    }
}
