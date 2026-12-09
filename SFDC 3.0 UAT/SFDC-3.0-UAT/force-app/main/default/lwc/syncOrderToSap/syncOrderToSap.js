import { LightningElement, api } from 'lwc';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import postDataToSAP from '@salesforce/apex/SAPIntegration.postOrderToSAP';
import checkParties from '@salesforce/apex/OrderSyncPrecheck.check';

export default class SyncOrderToSap extends LightningElement {
    _recordId;
    result;
    showSpinner = false;

    // recordId arrives after connectedCallback in quick actions, so load on set.
    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        if (value && value !== this._recordId) {
            this._recordId = value;
            this.loadCheck();
        }
    }

    loadCheck() {
        this.showSpinner = true;
        checkParties({ orderId: this._recordId })
            .then((r) => { this.result = r; })
            .catch((error) => this.showToast('Error', error.body ? error.body.message : 'Failed to validate accounts.', 'error'))
            .finally(() => { this.showSpinner = false; });
    }

    get canProceed() {
        return this.result && this.result.ok;
    }

    get orderTitle() {
        return this.result && this.result.orderName ? 'Order: ' + this.result.orderName : 'Order';
    }

    get quoteTitle() {
        return this.result && this.result.quoteName ? 'Quote: ' + this.result.quoteName : 'Quote';
    }

    get issueTitle() {
        const n = this.result.errors.length;
        return `${n} issue${n === 1 ? '' : 's'} to fix before syncing to SAP`;
    }

    get orderRows() {
        return this.toRows(this.result.orderParties);
    }

    get quoteRows() {
        return this.toRows(this.result.quoteParties);
    }

    toRows(parties) {
        return parties.map((p) => ({
            role: p.role,
            name: p.name,
            url: p.accountId ? '/' + p.accountId : null,
            issue: p.issue,
            meta: p.accountId ? `SAP ${p.sapCode || 'missing'} · ${p.status || 'No status'}` : '',
            icon: p.valid ? 'utility:success' : 'utility:error',
            variant: p.valid ? 'success' : 'error',
            alt: p.valid ? 'Passed' : 'Failed'
        }));
    }

    syncOrder() {
        this.showSpinner = true;
        postDataToSAP({ orderId: this._recordId })
            .then((result) => {
                if (result.statusCode === 200) {
                    this.showToast('Success', 'Order data sent to SAP successfully. ', 'success');
                } else {
                    this.showToast('Error', result.responseBody || 'Failed to send order data to SAP.', 'error');
                }
            })
            .catch((error) => {
                this.showToast('Error', error.body ? error.body.message : 'Failed to send order data to SAP.', 'error');
            })
            .finally(() => {
                this.showSpinner = false;
                notifyRecordUpdateAvailable([{ recordId: this._recordId }]);
                this.close();
            });
    }

    close() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}