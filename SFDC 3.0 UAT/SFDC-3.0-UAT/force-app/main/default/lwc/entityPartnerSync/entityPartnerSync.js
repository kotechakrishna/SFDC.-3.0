/**
 * entityPartnerSync.js
 * "Sync Partner Functions" quick action on the Entity. Lists the Entity's Sold-To branches with partner
 * functions not yet in SAP and pushes them one Sold-To per Apex call (a callout can't follow DML in the same
 * transaction). Each push uses the existing customer update; on success the partner functions get
 * "SAP partner synced" and the Entity's "Partner Sync Pending" is recalculated.
 */
import { LightningElement, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getPendingSoldTos from '@salesforce/apex/PartnerFunctionSyncController.getPendingSoldTos';
import syncSoldTo from '@salesforce/apex/PartnerFunctionSyncController.syncSoldTo';

export default class EntityPartnerSync extends LightningElement {

    _recordId;
    rows = [];
    loading = false;
    syncing = false;
    synced = false;
    error;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (value) {
            this.load();
        }
    }

    async load() {
        this.loading = true;
        this.error = undefined;
        try {
            const data = await getPendingSoldTos({ entityId: this._recordId });
            this.rows = data.map(row => ({
                ...row,
                sapLabel: row.sapCode ? `SAP ${row.sapCode}` : 'no SAP code',
                resultMessage: undefined,
                resultClass: undefined
            }));
        } catch (e) {
            this.error = e?.body?.message ?? 'Pending partner functions could not be loaded.';
        } finally {
            this.loading = false;
        }
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get showEmpty() {
        return !this.loading && !this.error;
    }

    get syncDisabled() {
        return this.loading || this.syncing || this.synced || !this.rows.some(row => row.canSync);
    }

    async handleSync() {
        this.syncing = true;
        let ok = 0;
        let failed = 0;
        for (const row of this.rows.filter(r => r.canSync)) {
            try {
                const result = await syncSoldTo({ soldToId: row.id });
                this.setResult(row.id, result.success, result.message);
                result.success ? ok++ : failed++;
            } catch (e) {
                this.setResult(row.id, false, e?.body?.message ?? 'Sync failed.');
                failed++;
            }
        }
        this.syncing = false;
        this.synced = true;
        await notifyRecordUpdateAvailable([{ recordId: this._recordId }]);
        this.dispatchEvent(new ShowToastEvent({
            title: failed ? 'Partner sync finished with errors' : 'Partner functions synced to SAP',
            message: `${ok} synced, ${failed} failed.`,
            variant: failed ? 'warning' : 'success'
        }));
    }

    setResult(id, success, message) {
        this.rows = this.rows.map(row => row.id === id
            ? { ...row, resultMessage: message, resultClass: success ? 'slds-text-color_success slds-m-top_xx-small' : 'slds-text-color_error slds-m-top_xx-small' }
            : row);
    }

    handleClose() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }
}