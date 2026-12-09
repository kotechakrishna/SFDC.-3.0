import { LightningElement, api, wire } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getPreview from '@salesforce/apex/AccountOwnerChangeNotifyController.getPreview';
import sendNotification from '@salesforce/apex/AccountOwnerChangeNotifyController.sendNotification';

/**
 * Account-only Quick Action: "Notify Contacts of Owner Change".
 *
 * Lets a user (re)send the existing Account_Owner_Change_Notification email on demand,
 * for an owner change that already happened where the notification was skipped at the
 * time (see AccountOwnerChangeNotifyController for exactly what is reused/unmodified).
 * recordId is auto-populated by the platform for a lightning__RecordAction target -
 * same convention genericOwnerManager uses on the Record Page placements.
 */
export default class NotifyContactsOwnerChange extends LightningElement {
    @api recordId;

    isLoading = true;
    isSending = false;
    loadError;
    preview;
    sendResult;

    @wire(getPreview, { accountId: '$recordId' })
    wiredPreview({ data, error }) {
        this.isLoading = false;
        if (data) {
            this.preview = data;
            this.loadError = undefined;
        } else if (error) {
            this.preview = undefined;
            this.loadError = this.reduceError(error);
        }
    }

    get hasPreview() {
        return !!this.preview;
    }

    get isEligible() {
        return !!(this.preview && this.preview.eligible);
    }

    get isSent() {
        return !!(this.sendResult && this.sendResult.success);
    }

    // Only the eligibility panel (Send/Cancel) shows before a send is attempted - once
    // sent (or once a load error surfaced) there is nothing left to confirm, only Close.
    get showEligibilityPanel() {
        return this.hasPreview && !this.isSent;
    }

    get contactCountLabel() {
        if (!this.preview) {
            return '';
        }
        return this.preview.contactCount === 1 ? '1 contact' : `${this.preview.contactCount} contacts`;
    }

    get isSendDisabled() {
        return this.isSending || !this.isEligible;
    }

    async handleSend() {
        this.isSending = true;
        try {
            const result = await sendNotification({ accountId: this.recordId });
            this.sendResult = result;
            this.showToast('Success', result.message, 'success');
        } catch (error) {
            this.showToast('Error', this.reduceError(error), 'error');
        } finally {
            this.isSending = false;
        }
    }

    handleClose() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    reduceError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return 'An unknown error occurred.';
    }
}