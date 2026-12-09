import { api, track } from 'lwc';
import LightningModal from 'lightning/modal';
import { formatValue, orDash } from 'c/pgpUtils';

/**
 * SAP Pricing popup (latest wireframe): one row per price component with the SAP
 * Standard Price, the SAP Customer Reference Price and "Your Price" (editable).
 *
 * Open with PgpSapPricingModal.open({ size: 'large', productName, customerName, quantity,
 *   currencyCode, locale, syncStatus, synced, readOnly, rows }).
 *   rows = [{ key, label, stdValue, refValue, yourValue, editable, pending, lockedReason }]
 * Resolves to { action: 'apply', values: { [key]: number|null } } (editable rows only),
 * or undefined on Cancel.
 */
export default class PgpSapPricingModal extends LightningModal {
    @api productName;
    @api customerName;
    @api quantity;
    @api currencyCode = 'INR';
    @api locale;
    @api syncStatus;
    /** true when SAP prices exist for this line (green status pill). */
    @api synced = false;
    @api readOnly = false;
    @api rows = [];

    @track values = [];

    connectedCallback() {
        this.values = (this.rows || []).map((r) => ({ ...r }));
    }

    fmt(value) {
        return orDash(formatValue(value, 'currency', { locale: this.locale, currency: this.currencyCode }));
    }

    get quantityLabel() {
        return orDash(formatValue(this.quantity, 'number', { locale: this.locale }));
    }

    get syncClass() {
        return this.synced ? 'sync ok' : 'sync none';
    }

    get applyDisabled() {
        return this.readOnly || !this.values.some((r) => r.editable);
    }

    get viewRows() {
        return this.values.map((r) => {
            const disabled = this.readOnly || !r.editable;
            let inputClass = 'inp';
            if (disabled) {
                inputClass += ' locked';
            } else if (r.pending) {
                inputClass += ' pending';
            }
            let inputTitle;
            if (r.lockedReason) {
                inputTitle = r.lockedReason;
            } else if (r.pending && !disabled) {
                inputTitle = 'Field not created in the org yet - value is kept for this session only.';
            }
            return {
                ...r,
                stdLabel: this.fmt(r.stdValue),
                minLabel: this.fmt(r.minValue),
                maxLabel: this.fmt(r.maxValue),
                inputValue: r.yourValue === null || r.yourValue === undefined ? '' : r.yourValue,
                disabled,
                inputClass,
                inputTitle
            };
        });
    }

    sum(key) {
        return this.values.reduce((s, r) => s + (Number(r[key]) || 0), 0);
    }

    get stdTotal() {
        return this.fmt(this.sum('stdValue'));
    }

    get minTotal() {
        return this.fmt(this.sum('minValue'));
    }

    get maxTotal() {
        return this.fmt(this.sum('maxValue'));
    }

    get yourTotal() {
        return this.fmt(this.sum('yourValue'));
    }

    handleInput(event) {
        const key = event.target.dataset.key;
        const raw = event.target.value;
        const value = raw === '' ? null : Number(raw);
        this.values = this.values.map((r) => (r.key === key ? { ...r, yourValue: value } : r));
    }

    handleCancel() {
        this.close();
    }


    handleApply() {
        const values = {};
        this.values.filter((r) => r.editable).forEach((r) => {
            values[r.key] = r.yourValue;
        });
        this.close({ action: 'apply', values });
    }
}