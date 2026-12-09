import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getContactRoles from '@salesforce/apex/OpportunityContactRolesController.getContactRoles';
import getEligibleContacts from '@salesforce/apex/OpportunityContactRolesController.getEligibleContacts';
import createContactRoles from '@salesforce/apex/OpportunityContactRolesController.createContactRoles';
import updateContactRoles from '@salesforce/apex/OpportunityContactRolesController.updateContactRoles';
import deleteContactRole from '@salesforce/apex/OpportunityContactRolesController.deleteContactRole';
import getRoleOptions from '@salesforce/apex/OpportunityContactRolesController.getRoleOptions';

const ROW_ACTIONS = [
    { label: 'Delete', name: 'delete' }
];

const COLUMNS = [
    { label: 'Contact Name', fieldName: 'contactUrl', type: 'url',
      typeAttributes: { label: { fieldName: 'contactName' }, target: '_self' } },
    { label: 'Role', fieldName: 'roles', type: 'text' },
    { label: 'Title', fieldName: 'title', type: 'text' },
    { label: 'Primary', fieldName: 'isPrimary', type: 'boolean' },
    { label: 'Phone', fieldName: 'phone', type: 'phone' },
    { label: 'Email', fieldName: 'email', type: 'email' },
    { label: 'Account Name', fieldName: 'accountUrl', type: 'url',
      typeAttributes: { label: { fieldName: 'accountName' }, target: '_self' } },
    { type: 'action', typeAttributes: { rowActions: ROW_ACTIONS } }
];

const EDIT_COLUMNS = [
    { label: 'Contact Name', fieldName: 'contactName', type: 'text' },
    { label: 'Roles', fieldName: 'roles', type: 'text', editable: true },
    { label: 'Primary', fieldName: 'isPrimary', type: 'boolean', editable: true },
    { label: 'Account', fieldName: 'accountName', type: 'text' }
];

const ELIGIBLE_COLUMNS = [
    { label: 'Name', fieldName: 'name', type: 'text' },
    { label: 'Account', fieldName: 'accountName', type: 'text' },
    { label: 'Source', fieldName: 'source', type: 'text' },
    { label: 'Roles', fieldName: 'roles', type: 'text', editable: true },
    { label: 'Title', fieldName: 'title', type: 'text' },
    { label: 'Email', fieldName: 'email', type: 'email' }
];

export default class OpportunityContactRolesManager extends LightningElement {
    @api recordId;

    rows = [];
    eligible = [];
    selectedIds = [];
    addDrafts = [];
    editDrafts = [];
    showAdd = false;
    showEdit = false;
    loading = false;
    columns = COLUMNS;
    editColumns = EDIT_COLUMNS;
    eligibleColumns = ELIGIBLE_COLUMNS;
    roleOptions = [];
    wiredRolesResult;

    @wire(getRoleOptions)
    wiredOptions({ data }) {
        if (data) { this.roleOptions = data.map(o => ({ label: o.label, value: o.value })); }
    }

    @wire(getContactRoles, { opportunityId: '$recordId' })
    wiredRoles(result) {
        this.wiredRolesResult = result;
        if (result.data) {
            this.rows = result.data;
        }
    }

    get addSaveDisabled() {
        return !this.selectedIds || this.selectedIds.length === 0;
    }

    get editSaveDisabled() {
        return !this.editDrafts || this.editDrafts.length === 0;
    }

    get editDisabled() {
        return !this.rows || this.rows.length === 0;
    }

    async openAdd() {
        this.showAdd = true;
        this.loading = true;
        this.selectedIds = [];
        this.addDrafts = [];
        try {
            this.eligible = await getEligibleContacts({ opportunityId: this.recordId });
        } catch (e) {
            this.toast('Error', this.msg(e), 'error');
        } finally {
            this.loading = false;
        }
    }

    closeAdd() { this.showAdd = false; }

    openEdit() {
        this.editDrafts = [];
        this.showEdit = true;
    }

    closeEdit() { this.showEdit = false; }

    onRowSelect(event) {
        this.selectedIds = event.detail.selectedRows.map(r => r.contactId);
    }

    onEligibleCellChange(event) {
        this.addDrafts = this._mergeDrafts(this.addDrafts, event.detail.draftValues || [], 'contactId');
    }

    onEditCellChange(event) {
        this.editDrafts = this._mergeDrafts(this.editDrafts, event.detail.draftValues || [], 'id');
    }

    onEditFieldChange(event) {
        const id = event.target.dataset.id;
        const field = event.target.dataset.field;
        const value = field === 'isPrimary' ? event.target.checked : event.target.value;
        const map = new Map(this.editDrafts.map(d => [d.id, { ...d }]));
        const prev = map.get(id) || { id };
        map.set(id, { ...prev, [field]: value });
        this.editDrafts = Array.from(map.values());
    }

    _mergeDrafts(current, incoming, keyField) {
        const map = new Map(current.map(d => [d[keyField], { ...d }]));
        incoming.forEach(d => {
            const prev = map.get(d[keyField]) || { [keyField]: d[keyField] };
            map.set(d[keyField], { ...prev, ...d });
        });
        return Array.from(map.values());
    }

    async saveAdd() {
        const drafts = new Map(this.addDrafts.map(d => [d.contactId, d.roles]));
        const selections = this.selectedIds.map(id => {
            const row = this.eligible.find(e => e.contactId === id);
            return {
                contactId: id,
                roles: drafts.has(id) ? drafts.get(id) : (row ? row.roles : null)
            };
        });
        this.loading = true;
        try {
            await createContactRoles({ opportunityId: this.recordId, selections });
            this.toast('Success', `Added ${selections.length} contact role(s)`, 'success');
            this.showAdd = false;
            await refreshApex(this.wiredRolesResult);
        } catch (e) {
            this.toast('Error', this.msg(e), 'error');
        } finally {
            this.loading = false;
        }
    }

    async saveEdit() {
        this.loading = true;
        try {
            await updateContactRoles({ updates: this.editDrafts });
            this.toast('Success', `Updated ${this.editDrafts.length} record(s)`, 'success');
            this.editDrafts = [];
            this.showEdit = false;
            await refreshApex(this.wiredRolesResult);
        } catch (e) {
            this.toast('Error', this.msg(e), 'error');
        } finally {
            this.loading = false;
        }
    }

    async onRowAction(event) {
        if (event.detail.action.name !== 'delete') return;
        const id = event.detail.row.id;
        if (!confirm('Delete this contact role?')) return;
        this.loading = true;
        try {
            await deleteContactRole({ ocrId: id });
            this.toast('Deleted', 'Contact role removed', 'success');
            await refreshApex(this.wiredRolesResult);
        } catch (e) {
            this.toast('Error', this.msg(e), 'error');
        } finally {
            this.loading = false;
        }
    }

    msg(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Unknown error';
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}