import { LightningElement, api } from 'lwc';

// Reusable read-only datatable: titled header, "X of Y items" count, search box and a vertically
// scrolling body. Callers pass lightning-datatable `columns` and `rows`; search covers every column
// (link columns are searched by their label field).
export default class GenericDataTable extends LightningElement {
    @api title = '';
    @api columns = [];
    @api keyField = 'id';
    @api tableHeight = 280; // column header + 6 rows
    @api visibleRows = 6;
    @api searchPlaceholder = 'Search this list...';

    _rows = [];
    searchTerm = '';

    @api
    get rows() {
        return this._rows;
    }
    set rows(value) {
        this._rows = Array.isArray(value) ? value : [];
    }

    get searchFields() {
        return (this.columns || []).map((c) => c.typeAttributes?.label?.fieldName || c.fieldName).filter(Boolean);
    }

    get filteredRows() {
        const term = this.searchTerm.trim().toLowerCase();
        if (!term) return this._rows;
        const fields = this.searchFields;
        return this._rows.filter((r) =>
            fields.some((f) => r[f] != null && String(r[f]).toLowerCase().includes(term))
        );
    }

    // Fixed height only once rows exceed visibleRows (the body then scrolls, column header stays
    // visible); with fewer rows the table shrinks to fit, leaving no blank space.
    get scrollStyle() {
        return this.filteredRows.length > this.visibleRows
            ? `height:${Number(this.tableHeight) || 280}px;`
            : '';
    }

    get countText() {
        return `${this.filteredRows.length} of ${this._rows.length} items`;
    }

    handleSearch(event) {
        this.searchTerm = event.target.value;
    }
}