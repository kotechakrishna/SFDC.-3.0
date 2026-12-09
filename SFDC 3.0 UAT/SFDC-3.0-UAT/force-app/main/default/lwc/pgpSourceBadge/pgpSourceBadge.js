import { LightningElement, api } from 'lwc';

/**
 * Where a value comes from. Shared by every PGP configuration screen.
 * 02-Oct-2026: the coloured source tag is no longer rendered (wireframe); the
 * component now shows only the help (i) icon. SOURCES stays for the schema and legend.
 */
export const SOURCES = {
    QUOTE: { key: 'QUOTE', label: 'Quote', description: 'from Quote record' },
    PRODUCT: { key: 'PRODUCT', label: 'Product', description: 'from Product record' },
    CUSTOMER: { key: 'CUSTOMER', label: 'Customer', description: 'from Account / Contact' },
    SAP: { key: 'SAP', label: 'SAP', description: 'synced from SAP (editable)' },
    FORMULA: { key: 'FORMULA', label: 'Formula', description: 'auto-calculated' },
    USER: { key: 'USER', label: 'User', description: 'manual entry' }
};

export default class PgpSourceBadge extends LightningElement {
    /** One of the SOURCES keys. */
    @api source;
    /** Optional formula / help text shown in a tooltip next to the badge. */
    @api help;

    get meta() {
        return SOURCES[this.source];
    }

    get label() {
        return this.meta ? this.meta.label : '';
    }

    get badgeClass() {
        return `tag tag-${(this.source || '').toLowerCase()}`;
    }
}