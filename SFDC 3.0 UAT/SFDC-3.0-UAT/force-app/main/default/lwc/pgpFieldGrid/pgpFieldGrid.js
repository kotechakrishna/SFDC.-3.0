import { LightningElement, api } from 'lwc';

/**
 * Labelled field grid (label + source badge above each value).
 *
 * fields = [{ key, label, source, help, cell }]   (cell: see c/pgpFieldInput)
 * Fires `fieldchange` with detail { key, value }.
 */
export default class PgpFieldGrid extends LightningElement {
    @api fields = [];
    @api columns = 4;

    get gridStyle() {
        return `grid-template-columns: repeat(${this.columns}, minmax(0, 1fr));`;
    }

    handleValueChange(event) {
        this.dispatchEvent(
            new CustomEvent('fieldchange', {
                detail: { key: event.currentTarget.dataset.key, value: event.detail.value }
            })
        );
    }
}