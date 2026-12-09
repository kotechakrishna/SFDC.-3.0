import { LightningElement, api } from 'lwc';

/**
 * Sticky summary bar. items = [{ key, label, value, grand }]; buttons go in the default slot.
 */
export default class PgpTotalsBar extends LightningElement {
    @api items = [];

    get viewItems() {
        return (this.items || []).map((i) => ({ ...i, itemClass: i.grand ? 'item grand' : 'item' }));
    }
}