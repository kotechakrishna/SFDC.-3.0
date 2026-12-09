/**
 * Generic helpers shared by PGP Lightning Web Components.
 * Import only what you need: import { getPath, formatValue } from 'c/pgpUtils';
 */
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

const DASH = '—';
const formatterCache = new Map();

/** Reads 'A.B.C' from a record; undefined if any hop is missing. */
export function getPath(record, path) {
    if (!record || !path) {
        return undefined;
    }
    return path.split('.').reduce((obj, part) => (obj === null || obj === undefined ? undefined : obj[part]), record);
}

export function isBlank(value) {
    return value === null || value === undefined || value === '';
}

/** Number from a number or a formatted string ('1,234.50'); null when blank or invalid. */
export function toNumber(value) {
    if (isBlank(value)) {
        return null;
    }
    const n = Number(String(value).replace(/,/g, ''));
    return Number.isFinite(n) ? n : null;
}

/** Cached Intl formatters - creating them is comparatively expensive. */
function formatter(Type, locale, options) {
    const key = `${Type.name}|${locale}|${JSON.stringify(options)}`;
    if (!formatterCache.has(key)) {
        formatterCache.set(key, new Type(locale, options));
    }
    return formatterCache.get(key);
}

/**
 * Formats a value for display.
 * format: 'currency' | 'number' | 'date' | 'datetime' | 'text' (default); booleans render Yes / No.
 * Returns '' for blank values (use `orDash` for an em dash).
 */
/** Org flag (Quote_Display_Setting__mdt): show the currency symbol beside money. Default off. */
let _showCurrencySymbol = false;
export function setShowCurrencySymbol(on) {
    _showCurrencySymbol = !!on;
}
export function showCurrencySymbol() {
    return _showCurrencySymbol;
}

export function formatValue(value, format, { locale, currency = 'INR' } = {}) {
    if (isBlank(value)) {
        return '';
    }
    if (format === 'currency' || format === 'number') {
        const n = toNumber(value);
        if (n === null) {
            return String(value);
        }
        // Currency shows the symbol only when the org flag is on; otherwise a plain 2-dp number.
        const options = format === 'currency' && _showCurrencySymbol
            ? { style: 'currency', currency, maximumFractionDigits: 2 }
            : { minimumFractionDigits: format === 'currency' ? 2 : 0, maximumFractionDigits: 2 };
        return formatter(Intl.NumberFormat, locale, options).format(n);
    }
    if (format === 'date' || format === 'datetime') {
        const d = new Date(value);
        const options = { day: '2-digit', month: 'short', year: 'numeric' };
        if (format === 'datetime') {
            Object.assign(options, { hour: '2-digit', minute: '2-digit' });
        }
        return Number.isNaN(d.getTime()) ? String(value) : formatter(Intl.DateTimeFormat, locale, options).format(d);
    }
    if (typeof value === 'boolean') {
        return value ? 'Yes' : 'No';
    }
    return cleanText(value);
}

/**
 * Plain text from formula output: <br> (from BR()) becomes ", ", other tags are
 * dropped, and empty parts left by blank address lines are removed.
 */
export function cleanText(value) {
    const text = String(value);
    if (!text.includes('<')) {
        return text;
    }
    return text
        .replace(/<br\s*\/?>/gi, ', ')
        .replace(/<[^>]*>/g, '')
        .split(',')
        .map((part) => part.trim())
        .filter((part) => part)
        .join(', ');
}

export function orDash(text) {
    return isBlank(text) ? DASH : text;
}

/** Readable message from Apex / UI API / JS errors. */
export function reduceError(error) {
    if (!error) {
        return 'Unknown error';
    }
    const body = error.body;
    if (body) {
        if (Array.isArray(body)) {
            return body.map((b) => b.message).join(', ');
        }
        if (body.pageErrors && body.pageErrors.length) {
            return body.pageErrors.map((p) => p.message).join(', ');
        }
        if (body.fieldErrors && Object.keys(body.fieldErrors).length) {
            return Object.values(body.fieldErrors).flat().map((f) => f.message).join(', ');
        }
        if (body.message) {
            return body.message;
        }
    }
    return error.message || String(error);
}

/** Dispatches a toast from any component. */
export function showToast(component, title, message, variant = 'info') {
    component.dispatchEvent(new ShowToastEvent({ title, message, variant }));
}

/** Maps a getPicklistValuesByRecordType result to { fieldApiName: [{ value, label }] }. */
export function picklistMap(data) {
    const map = {};
    if (data && data.picklistFieldValues) {
        Object.entries(data.picklistFieldValues).forEach(([field, info]) => {
            map[field] = info.values.map((v) => ({ value: v.value, label: v.label }));
        });
    }
    return map;
}