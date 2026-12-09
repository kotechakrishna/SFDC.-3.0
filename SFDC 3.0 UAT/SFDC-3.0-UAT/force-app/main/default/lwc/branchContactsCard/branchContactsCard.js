import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getBranchRows from '@salesforce/apex/ACRRowService.getBranchRows';

// Contact Role and Relationship Role are display-only (derived in ACRRowService, mutually exclusive
// per Contact-Account row), so each row shows at most one role pill.
const COLUMNS = [
    { key: 'contactName', label: 'Contact' },
    { key: 'accountName', label: 'Account' },
    { key: 'roleLabel', label: 'Role' },
    { key: 'email', label: 'Email' },
    { key: 'mobilePhone', label: 'Mobile' },
    { key: 'phone', label: 'Business' }
];
const AVATAR_COLORS = ['#0176d3', '#5a1a8a', '#136c39', '#8a4b08', '#05626b', '#c23934'];

export default class BranchContactsCard extends LightningElement {
    @api tableHeight = 320;

    rows = [];
    searchTerm = '';
    sortKey = 'contactName';
    sortDir = 'asc';
    loaded = false;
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
            this.rows = data.map((r, i) => ({
                ...r,
                key: r.acrId || String(i),
                roleLabel: r.contactRole || r.role || '',
                roleClass: r.contactRole ? 'pill pill-contact' : 'pill pill-rel',
                contactUrl: '/' + r.contactId,
                accountUrl: '/' + r.accountId,
                initials: this.initials(r.contactName),
                avatarStyle: `background:${AVATAR_COLORS[i % AVATAR_COLORS.length]}`,
                emailHref: r.email ? 'mailto:' + r.email : null,
                mobileHref: r.mobilePhone ? 'tel:' + r.mobilePhone : null,
                phoneHref: r.phone ? 'tel:' + r.phone : null
            }));
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Could not load contacts',
                message: e?.body?.message || e?.message || 'Unknown error',
                variant: 'error'
            }));
        } finally {
            this.loaded = true;
        }
    }

    initials(name) {
        const parts = (name || '').trim().split(/\s+/).filter(Boolean);
        if (!parts.length) return '?';
        return (parts[0][0] + (parts.length > 1 ? parts[parts.length - 1][0] : '')).toUpperCase();
    }

    get viewColumns() {
        return COLUMNS.map((c) => {
            const active = c.key === this.sortKey;
            return {
                ...c,
                icon: active ? (this.sortDir === 'asc' ? 'utility:arrowup' : 'utility:arrowdown') : null,
                ariaSort: active ? (this.sortDir === 'asc' ? 'ascending' : 'descending') : 'none'
            };
        });
    }

    get visibleRows() {
        const term = this.searchTerm.trim().toLowerCase();
        let out = this.rows;
        if (term) {
            out = out.filter((r) => COLUMNS.some((c) => (r[c.key] || '').toLowerCase().includes(term)));
        }
        const dir = this.sortDir === 'asc' ? 1 : -1;
        const key = this.sortKey;
        return [...out].sort((a, b) => dir * (a[key] || '').localeCompare(b[key] || '', undefined, { sensitivity: 'base' }));
    }

    get countLabel() {
        const shown = this.visibleRows.length;
        return shown === this.rows.length ? String(shown) : `${shown} of ${this.rows.length}`;
    }

    get isEmpty() {
        return this.loaded && this.visibleRows.length === 0;
    }

    get emptyText() {
        return this.rows.length ? 'No contacts match your search.' : 'No branch contacts found.';
    }

    get scrollStyle() {
        return `max-height:${this.tableHeight}px;`;
    }

    handleSearch(event) {
        this.searchTerm = event.target.value || '';
    }

    handleSort(event) {
        const key = event.currentTarget.dataset.key;
        if (key === this.sortKey) {
            this.sortDir = this.sortDir === 'asc' ? 'desc' : 'asc';
        } else {
            this.sortKey = key;
            this.sortDir = 'asc';
        }
    }
}