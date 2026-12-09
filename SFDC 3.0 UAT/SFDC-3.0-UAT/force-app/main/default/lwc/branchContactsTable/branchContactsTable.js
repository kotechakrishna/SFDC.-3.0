import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getBranchRows from '@salesforce/apex/ACRRowService.getBranchRows';

// Contact Role and Relationship Role are display-only (derived in ACRRowService, mutually exclusive
// per Contact-Account row).
const COLUMNS = [
    { label: 'Contact Name', fieldName: 'contactUrl', type: 'url', wrapText: true,
        typeAttributes: { label: { fieldName: 'contactName' }, target: '_blank' } },
    { label: 'Account Name', fieldName: 'accountUrl', type: 'url', wrapText: true,
        typeAttributes: { label: { fieldName: 'accountName' }, target: '_blank' } },
    { label: 'Contact Role', fieldName: 'contactRole', type: 'text', wrapText: true },
    { label: 'Relationship Role', fieldName: 'role', type: 'text', wrapText: true },
    { label: 'Email', fieldName: 'email', type: 'email', wrapText: true },
    { label: 'Mobile Phone', fieldName: 'mobilePhone', type: 'phone', wrapText: true },
    { label: 'Business Phone', fieldName: 'phone', type: 'phone', wrapText: true }
];

export default class BranchContactsTable extends LightningElement {
    @api tableHeight = 280; // column header + 6 rows

    columns = COLUMNS;
    rows = [];
    _recordId;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (value) this.loadRows();
    }

    async loadRows() {
        try {
            const data = await getBranchRows({ parentAccountId: this._recordId });
            this.rows = data.map((r) => ({
                ...r,
                contactUrl: '/' + r.contactId,
                accountUrl: '/' + r.accountId
            }));
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Could not load contacts',
                message: e?.body?.message || e?.message || 'Unknown error',
                variant: 'error'
            }));
        }
    }
}