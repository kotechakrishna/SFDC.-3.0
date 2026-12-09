import { LightningElement, api } from 'lwc';

const PENDING_TITLE = 'Field not created in the org yet - this value is shown for reference and is not saved.';

/**
 * One value cell: read-only text, a text/number input or a picklist.
 * Uses native controls (not lightning-combobox) so drop-downs are not clipped
 * inside scrolling tables.
 *
 * cell = {
 *   label, value, display, readOnly, inputType: 'text' | 'number' | 'date' | 'select',
 *   options: [{ value, label }], placeholder, pending, emphasis, align: 'right' | 'center',
 *   lockedReason (tooltip when greyed out by a rule, e.g. "Enabled when Decoration = Yes")
 * }
 * Fires `valuechange` with detail { value }.
 */
export default class PgpFieldInput extends LightningElement {
    @api cell = {};
    /** 'cell' = dense table look (borderless read-only text, slim editable box); default = form look. */
    @api variant;

    get isSelect() {
        return !this.cell.readOnly && this.cell.inputType === 'select';
    }

    get isInput() {
        return !this.cell.readOnly && !this.isSelect;
    }

    /** Editable price: shown with the currency symbol in front (21-Oct-2026). */
    get isCurrencyInput() {
        return this.isInput && !!this.cell.currencySymbol;
    }

    get curWrapClass() {
        return `curwrap${this.variantClass}`;
    }

    get inputType() {
        const t = this.cell.inputType;
        return t === 'number' || t === 'date' ? t : 'text';
    }

    get step() {
        return this.cell.inputType === 'number' ? 'any' : undefined;
    }

    get value() {
        const v = this.cell.value;
        if (v === null || v === undefined) {
            return '';
        }
        // <input type="date"> needs YYYY-MM-DD; datetimes arrive as ISO strings.
        return this.cell.inputType === 'date' && typeof v === 'string' ? v.slice(0, 10) : v;
    }

    get display() {
        const d = this.cell.display;
        return d === null || d === undefined || d === '' ? '—' : d;
    }

    get options() {
        const current = this.value === '' ? '' : String(this.value);
        const list = [{ value: '', label: this.cell.placeholder || '--None--' }].concat(this.cell.options || []);
        if (current && !list.some((o) => String(o.value) === current)) {
            list.push({ value: current, label: current });
        }
        return list.map((o) => ({ ...o, selected: String(o.value) === current }));
    }

    get title() {
        if (this.cell.lockedReason) {
            return this.cell.lockedReason;
        }
        return this.cell.pending ? PENDING_TITLE : undefined;
    }

    get alignClass() {
        return this.cell.align ? ` ta-${this.cell.align}` : '';
    }

    get variantClass() {
        return this.variant ? ` v-${this.variant}` : '';
    }

    get pendingClass() {
        return this.cell.pending ? ' pending' : '';
    }

    get inputClass() {
        return `inp${this.alignClass}${this.pendingClass}${this.variantClass}`;
    }

    get selectClass() {
        return `inp${this.pendingClass}${this.variantClass}`;
    }

    get roClass() {
        return `ro${this.alignClass}${this.pendingClass}${this.cell.emphasis ? ' emphasis' : ''}${this.variantClass}`;
    }

    handleChange(event) {
        this.dispatchEvent(new CustomEvent('valuechange', { detail: { value: event.target.value } }));
    }
}