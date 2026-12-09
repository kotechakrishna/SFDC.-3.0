import { LightningElement, api } from 'lwc';

/**
 * Parameters as rows, records as columns (quote lines, MOQ tiers, ...).
 *
 * columns  = [{ key, title, number, subtitle, badgeLabel, badgeVariant: 'ok'|'wait'|'na', info: [{ key, label, value }] (hover pop-up),
 *               actions: [{ name, iconName, title }], highlighted }]
 * sections = [{ key, title, collapsible, expanded, rows: [{ key, label, hint, source, help, isTotal, isGrand,
 *               cells: [{ key (= column key), ...cell }] }] }]   (cell: see c/pgpFieldInput)
 *
 * Titled sections collapse when `collapsible` is true; `expanded` sets the initial state
 * (default collapsed). The user's open / closed choice is kept across re-renders.
 *
 * Layout: columns share the width down to `minColumnWidth` px; past that the table
 * scrolls sideways with the Parameter column frozen. With `maxHeight` (any CSS length)
 * the table scrolls vertically inside that height and the header row stays frozen.
 *
 * Events: `cellchange` { rowKey, columnKey, value }, `columnaction` { columnKey, action },
 *         `headeraction` (when headerActionLabel is set).
 */
const PARAMETER_COLUMN_WIDTH = 200;

export default class PgpParameterMatrix extends LightningElement {
    @api columns = [];
    @api sections = [];
    @api parameterLabel = 'Parameter';
    @api headerActionLabel;
    @api minColumnWidth = 170;
    @api maxHeight;
    /** Small text under the parameter column title, e.g. "All prices are per 1000 pcs". */
    @api parameterHint;
    /** How many columns fit on screen at once (wider columns); the others scroll sideways. */
    @api visibleColumns;
    /** Hide the column header row (for a table that continues one shown above it). */
    @api hideHeader = false;
    /** Two fields per row: label pair on the left, both values side by side in each column (14-Oct-2026). */
    @api pairFields = false;
    /** Single-column tables: two fields per row as 'Label [value]  Label [value]' across the full width (14-Oct-2026). */
    @api inlinePairs = false;

    get showHeader() {
        return !this.hideHeader;
    }

    /** section key -> open (only for sections the user toggled). */
    toggled = {};

    get columnCount() {
        return (this.columns || []).length + 1;
    }

    get tableStyle() {
        const n = (this.columns || []).length;
        const minWidth = PARAMETER_COLUMN_WIDTH + n * Number(this.minColumnWidth);
        const visible = Number(this.visibleColumns);
        if (visible > 0 && n > visible) {
            // Each column = 1/visible of the space beside the parameter column; the rest scroll.
            // cqw = width of the .scroll container (container-type: inline-size).
            const p = PARAMETER_COLUMN_WIDTH;
            return `width: calc(${p}px + ${n} * ((100cqw - ${p}px) / ${visible})); min-width: ${minWidth}px;`;
        }
        return `min-width: ${minWidth}px;`;
    }

    get scrollStyle() {
        return this.maxHeight ? `max-height: ${this.maxHeight}; overflow: auto;` : '';
    }

    get viewColumns() {
        return (this.columns || []).map((c) => ({
            ...c,
            actions: c.actions || [],
            hasNumber: c.number !== undefined && c.number !== null,
            thClass: c.highlighted ? 'colh highlighted' : 'colh',
            hasInfo: !!(c.info && c.info.length),
            titleAttr: c.info && c.info.length ? undefined : c.title, // the pop-up replaces the plain tooltip
            subClass: c.subtitleClass ? `psub ${c.subtitleClass}` : 'psub',
            badgeClass: `badge badge-${c.badgeVariant || 'na'}`
        }));
    }

    get viewSections() {
        return (this.sections || []).map((s) => {
            const collapsible = !!(s.title && s.collapsible);
            const open = !collapsible || (s.key in this.toggled ? this.toggled[s.key] : !!s.expanded);
            let grpClass = 'grp';
            if (!s.title) {
                grpClass = 'grp hidden'; // a section without a title renders no group row
            } else if (collapsible) {
                grpClass = open ? 'grp tog open' : 'grp tog';
            }
            return {
                ...s,
                collapsible,
                grpClass,
                chevron: open ? 'utility:chevrondown' : 'utility:chevronright',
                ariaExpanded: String(open),
                rows: open
                    ? this.pairUp(s.rows.map((r) => {
                          let rowClass = 'prow';
                          if (r.isGrand) {
                              rowClass = 'total grand';
                          } else if (r.isTotal) {
                              rowClass = 'total';
                          } else if (r.highlight) {
                              rowClass = 'prow hl'; // e.g. Decoration Type: choosing a value opens more fields
                          }
                          return { ...r, rowClass };
                      }))
                    : []
            };
        });
    }

    /**
     * With pairFields, consecutive plain rows are merged two at a time: the left cell lists both labels and every
     * column cell shows both values side by side under small captions. Totals and highlighted rows stay on their own.
     */
    pairUp(rows) {
        if (!this.pairFields && !this.inlinePairs) {
            return rows.map((r) => ({ ...r, isPair: false, isInline: false }));
        }
        if (this.inlinePairs) {
            // Decoration Type flows in the grid like any other field (16-Oct-2026); only totals stay on their own line.
            const single = (r) => r.isTotal || r.isGrand;
            // Single-column tables: plain rows flow as 'Label [value]' in a responsive grid (3-4 per row on wide screens).
            const blocks = [];
            let block = null;
            rows.forEach((r) => {
                if (single(r)) {
                    block = null;
                    // totals: one compact bar - label and a large value (16-Oct-2026)
                    const total = (r.cells || [])[0] || {};
                    blocks.push({
                        ...r, isPair: false, isInline: false, isTotalBar: true,
                        rowClass: r.isGrand ? 'tbrow grand-bar' : 'tbrow',
                        totalValue: total.display || '—'
                    });
                    return;
                }
                if (!block) {
                    block = { key: 'blk_' + r.key, isPair: false, isInline: true, rowClass: 'prow iblock', fields: [] };
                    blocks.push(block);
                }
                const cell = (r.cells || [])[0] || {};
                block.fields.push({ key: r.key, label: r.label, source: r.source, help: r.help, cell, column: cell.key });
            });
            return blocks;
        }
        const single = (r) => r.isTotal || r.isGrand || r.highlight;
        const out = [];
        for (let i = 0; i < rows.length; i++) {
            const a = rows[i];
            const b = rows[i + 1];
            if (single(a) || !b || single(b)) {
                out.push({ ...a, isPair: false, isInline: false });
                continue;
            }
            out.push({
                key: a.key + '__' + b.key,
                isPair: true,
                isInline: this.inlinePairs,
                rowClass: this.inlinePairs ? 'prow ipairrow' : 'prow pair',
                a,
                b,
                pairCells: a.cells.map((cell, c) => ({ key: cell.key, a: cell, b: b.cells[c] }))
            });
            i++;
        }
        return out;
    }

    handleToggle(event) {
        const key = event.currentTarget.dataset.section;
        const section = (this.sections || []).find((s) => s.key === key);
        const open = key in this.toggled ? this.toggled[key] : !!(section && section.expanded);
        this.toggled = { ...this.toggled, [key]: !open };
    }

    handleCellChange(event) {
        const { row, column } = event.currentTarget.dataset;
        this.dispatchEvent(
            new CustomEvent('cellchange', {
                detail: { rowKey: row, columnKey: column, value: event.detail.value }
            })
        );
    }

    handleColumnAction(event) {
        const { column, action } = event.currentTarget.dataset;
        this.dispatchEvent(new CustomEvent('columnaction', { detail: { columnKey: column, action } }));
    }

    handleHeaderAction() {
        this.dispatchEvent(new CustomEvent('headeraction'));
    }
}