import { LightningElement, api } from 'lwc';

/**
 * MOQ pricing grid (wireframe Screen 4): price components as rows; columns are
 * Standard / Budgeted, Customer Reference and MOQ 1..n (quantity editable in the header).
 * Purely presentational - the parent owns the data and recalculates on every event.
 *
 * columns = [{ index, label, qty, qtyError, selected, canRemove }]
 * rows    = [{ key, label, hint, type: 'inc' | 'comp' | 'qty' | 'span' | 'total',
 *              std (cell for c/pgpFieldInput), refLabel, stdLabel, cell (span rows),
 *              cells: [{ index, value, display, readOnly, title, placeholder }] }]
 *
 * Events: qtychange { index, value }, cellchange { rowKey, index, value },
 *         rowchange { rowKey, value } (Standard column / full-width rows), select { index },
 *         add, remove { index }
 */
const PARAM_WIDTH = 260;
const FIXED_WIDTH = 170;
const MOQ_WIDTH = 140;

export default class PgpMoqGrid extends LightningElement {
    @api columns = [];
    @api rows = [];
    @api step = 1000;
    @api readOnly = false;
    @api canAdd = false;
    @api addTitle;
    @api error;
    @api note;

    /** The "+ MOQ" column only appears when adding is allowed (the Configure Quote screen uses fixed MOQ 1-4). */
    get showAdd() {
        return !this.readOnly && this.canAdd;
    }

    get addDisabled() {
        return !this.canAdd;
    }

    /** Columns after the label: Standard, Reference, MOQs (+ add column). */
    get spanCols() {
        return 2 + (this.columns || []).length + (this.showAdd ? 1 : 0);
    }

    get tableStyle() {
        const n = (this.columns || []).length;
        return `min-width: ${PARAM_WIDTH + 2 * FIXED_WIDTH + n * MOQ_WIDTH + (this.showAdd ? 90 : 0)}px;`;
    }

    get viewColumns() {
        return (this.columns || []).map((c) => ({
            ...c,
            key: `moq-${c.index}`,
            thClass: c.selected ? 'moqcol sel' : 'moqcol',
            qtyClass: c.qtyError ? 'qty bad' : 'qty',
            qtyTitle: c.qtyError || undefined,
            selClass: c.selected ? 'selbtn on' : 'selbtn',
            selLabel: c.selected ? '✓ Selected' : 'Select',
            selDisabled: this.readOnly || c.canSelect === false,
            qtyPlaceholder: c.index === 0 ? 'Required' : 'Optional'
        }));
    }

    get viewRows() {
        return (this.rows || []).map((r) => {
            let rowClass = 'prow';
            if (r.type === 'total') {
                rowClass = 'total';
            } else if (r.type === 'inc') {
                rowClass = 'prow inc';
            } else if (r.highlight) {
                rowClass = 'prow hl'; // e.g. Decoration Type: choosing a value opens more fields
            }
            return {
                ...r,
                rowClass,
                isSpan: r.type === 'span',
                isTotal: r.type === 'total',
                cells: (r.cells || []).map((c) => ({
                    ...c,
                    key: `${r.key}-${c.index}`,
                    ariaLabel: `${r.label} MOQ ${c.index + 1}`,
                    inputClass: 'inp'
                }))
            };
        });
    }

    fire(name, detail) {
        this.dispatchEvent(new CustomEvent(name, { detail }));
    }

    handleQty(event) {
        this.fire('qtychange', { index: Number(event.target.dataset.index), value: event.target.value });
    }

    handleCell(event) {
        const { row, index } = event.target.dataset;
        this.fire('cellchange', { rowKey: row, index: Number(index), value: event.target.value });
    }

    handleRowChange(event) {
        this.fire('rowchange', { rowKey: event.currentTarget.dataset.row, value: event.detail.value });
    }

    handleSelect(event) {
        this.fire('select', { index: Number(event.currentTarget.dataset.index) });
    }

    handleAdd() {
        this.fire('add', {});
    }

    handleRemove(event) {
        this.fire('remove', { index: Number(event.currentTarget.dataset.index) });
    }
}