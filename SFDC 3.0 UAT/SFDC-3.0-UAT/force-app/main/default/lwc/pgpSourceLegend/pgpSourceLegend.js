import { LightningElement, api } from 'lwc';
import { SOURCES } from 'c/pgpSourceBadge';

export default class PgpSourceLegend extends LightningElement {
    /** Hide the long descriptions and show badges only. */
    @api compact = false;

    get items() {
        return Object.values(SOURCES).map((s) => ({
            key: s.key,
            description: this.compact ? (s.key === 'SAP' ? '(editable)' : '') : s.description
        }));
    }
}