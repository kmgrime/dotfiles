// Himmelblau PAM message parser matching /usr/share/gnome-shell/extensions/qr-greeter@himmelblau-idm.org

const FIDO_INSERT_PREFIX = "[FIDO_INSERT] ";
const FIDO_TOUCH_PREFIX = "[FIDO_TOUCH] ";
const QR_BT_PREFIX = "[QR_BT] ";
const QR_BT_LABEL_PREFIX = "[QR_BT_LABEL] ";
const TOTP_QR_PREFIX = "[TOTP_QR] ";
const URL_RE = /https?:\/\/[^\s<>"')\]]+/g;

export function extractUserCode(message) {
    if (!message) return "";
    const urlMatch = message.match(/[?&]user_code=([A-Z0-9-]+)/i);
    if (urlMatch) return urlMatch[1].toUpperCase();
    const sentenceMatch = message.match(/enter the code\s+([A-Z0-9-]{6,12})/i);
    if (sentenceMatch) return sentenceMatch[1].toUpperCase();
    const hyphenMatch = message.match(/\b([A-Z0-9]{4,5}-[A-Z0-9]{4,5})\b/i);
    if (hyphenMatch) return hyphenMatch[1].toUpperCase();
    return "";
}

function selectBestUrl(message) {
    if (!message) return "";
    URL_RE.lastIndex = 0;
    const urls = message.match(URL_RE);
    if (!urls || urls.length === 0) return "";
    const withCode = urls.find(u => /[?&]user_code=|user_code%3D/i.test(u));
    if (withCode) return withCode;
    let best = urls[0];
    for (let i = 0; i < urls.length; i++) {
        for (let j = 0; j < urls.length; j++) {
            if (i !== j && urls[i].startsWith(urls[j]) && urls[i].length > best.length) {
                best = urls[i];
            }
        }
    }
    return best;
}

export function parseInfoMessage(raw, prevState) {
    const state = {
        infoText: prevState ? prevState.infoText : "",
        qrPayload: prevState ? prevState.qrPayload : "",
        qrCaption: prevState ? prevState.qrCaption : "",
        userCode: prevState ? prevState.userCode : "",
        fidoPrompt: prevState ? prevState.fidoPrompt : "",
        qrBtLabel: prevState ? prevState.qrBtLabel : ""
    };

    const msg = String(raw || "").trim();
    if (!msg) return state;

    const lines = msg.split("\n");
    const hasTaggedLine = lines.some(line =>
        line.startsWith(FIDO_INSERT_PREFIX) ||
        line.startsWith(FIDO_TOUCH_PREFIX) ||
        line.startsWith(QR_BT_PREFIX) ||
        line.startsWith(QR_BT_LABEL_PREFIX) ||
        line.startsWith(TOTP_QR_PREFIX)
    );

    if (hasTaggedLine) {
        const plainLines = [];
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            if (line.startsWith(QR_BT_LABEL_PREFIX)) {
                state.qrBtLabel = line.substring(QR_BT_LABEL_PREFIX.length).trim();
                if (state.qrPayload) state.qrCaption = state.qrBtLabel;
            } else if (line.startsWith(QR_BT_PREFIX)) {
                state.qrPayload = line.substring(QR_BT_PREFIX.length).trim();
                state.qrCaption = state.qrBtLabel || "Scan with your authenticator app";
                state.userCode = "";
                if (state.fidoPrompt) state.infoText = state.fidoPrompt;
            } else if (line.startsWith(TOTP_QR_PREFIX)) {
                state.qrPayload = line.substring(TOTP_QR_PREFIX.length).trim();
                state.qrCaption = "Scan with your authenticator app";
                state.userCode = "";
            } else if (line.startsWith(FIDO_INSERT_PREFIX)) {
                state.fidoPrompt = line.substring(FIDO_INSERT_PREFIX.length).trim();
                state.infoText = state.fidoPrompt;
            } else if (line.startsWith(FIDO_TOUCH_PREFIX)) {
                state.fidoPrompt = line.substring(FIDO_TOUCH_PREFIX.length).trim();
                state.infoText = state.fidoPrompt;
            } else if (line.trim().length > 0) {
                plainLines.push(line.trim());
            }
        }
        if (plainLines.length > 0) {
            state.infoText = plainLines.join("\n");
        }
        return state;
    }

    state.infoText = msg;
    const url = selectBestUrl(msg);
    if (url && url.length <= 500) {
        state.qrPayload = url;
        state.userCode = extractUserCode(msg);
        state.qrCaption = "Scan with your phone";
    } else {
        state.qrPayload = "";
        state.userCode = "";
        state.qrCaption = "";
    }

    return state;
}
