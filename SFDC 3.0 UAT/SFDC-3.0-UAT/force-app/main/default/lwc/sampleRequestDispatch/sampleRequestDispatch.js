import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import USER_ID from '@salesforce/user/Id';
import PROFILE_NAME_FIELD from '@salesforce/schema/User.Profile.Name';
import DISPATCH_PROFILES from '@salesforce/label/c.Sample_Dispatch_Profiles';
import findRequestByName from '@salesforce/apex/SampleRequestController.findRequestByName';
import saveDispatchDetails from '@salesforce/apex/SampleRequestController.saveDispatchDetails';
import getPicklistValues from '@salesforce/apex/SampleRequestController.getPicklistValues';

// Outlook/Gmail email application pane (lightning__Inbox) component.
// Only on "Sample Request Required" emails: extracts the Sample Request Name (SR-####) from
// the subject, loads the record and lets the sample manager confirm dispatch details.
// An already dispatched request first asks "send it again?" before the form opens; a cancelled
// (or void) request shows a message and no form.

const STATE = {
    LOADING: 'loading',
    NOT_FOUND: 'notFound',
    ALREADY_DISPATCHED: 'alreadyDispatched',
    CANCELLED: 'cancelled',
    FORM: 'form',
    SUCCESS: 'success',
    ERROR: 'error'
};

const SR_PATTERN = /\((SR-\d+)\)/;
// Subject of the Sample_Request_New email ("Sample Request Required - <material> (SR-0001)");
// dispatched / cancelled emails and replies to them don't open the form.
const REQUIRED_PATTERN = /sample request required/i;
const DISPATCHED_STATUSES = ['Dispatched', 'Delivered'];
const CANCELLED_STATUSES = ['Cancelled', 'Void'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// '2026-11-20' -> '20 Nov 2026' (same format as the emails)
function formatDate(value) {
    const parts = value ? String(value).split('-') : [];
    if (parts.length !== 3) {
        return value || '';
    }
    return `${Number(parts[2])} ${MONTHS[Number(parts[1]) - 1]} ${parts[0]}`;
}

function reduceErrors(error) {
    const errors = Array.isArray(error) ? error : [error];
    return errors
        .filter((e) => !!e)
        .map((e) => {
            if (Array.isArray(e.body)) {
                return e.body.map((b) => b.message).join(', ');
            }
            if (e.body && typeof e.body.message === 'string' && e.body.message) {
                return e.body.message;
            }
            if (e.body && e.body.pageErrors && e.body.pageErrors.length) {
                return e.body.pageErrors.map((p) => p.message).join(', ');
            }
            if (typeof e.message === 'string') {
                return e.message;
            }
            return e.statusText;
        })
        .filter((message) => !!message)
        .join(', ') || 'An unknown error occurred.';
}

export default class SampleRequestDispatch extends LightningElement {
    _subject;
    _reqName;
    _connected = false;
    _loadSequence = 0;

    state = STATE.LOADING;
    // Shown only to the profiles listed in label Sample_Dispatch_Profiles (comma separated);
    // the default Outlook pane can't filter components by profile itself.
    canDispatch = false;
    isSaving = false;
    errorMessage;
    request;
    trackingLink = '';
    dispatchDate;
    trackingNumber = '';
    courier = '';
    courierOptions = [];

    // ------------------------------------------------------------------ platform inputs

    @wire(getRecord, { recordId: USER_ID, fields: [PROFILE_NAME_FIELD] })
    wiredUser({ data }) {
        if (!data) {
            return;
        }
        const profileName = (getFieldValue(data, PROFILE_NAME_FIELD) || '').toLowerCase();
        const allowed = (DISPATCH_PROFILES || '')
            .split(',')
            .map((name) => name.trim().toLowerCase())
            .filter((name) => !!name);
        this.canDispatch = !!profileName && allowed.includes(profileName);
    }

    @api
    get subject() {
        return this._subject;
    }
    set subject(value) {
        this._subject = value;
        const match = value && REQUIRED_PATTERN.test(value) ? value.match(SR_PATTERN) : null;
        const next = match ? match[1] : undefined;
        if (next !== this._reqName) {
            this._reqName = next;
            if (this._connected) {
                this.loadRecord();
            }
        }
    }

    connectedCallback() {
        this._connected = true;
        this.loadCourierOptions();
        if (this._reqName) {
            this.loadRecord();
        } else {
            this.state = STATE.NOT_FOUND;
        }
    }

    async loadCourierOptions() {
        try {
            const result = await getPicklistValues();
            if (result && Array.isArray(result.courierValues)) {
                this.courierOptions = result.courierValues.map((v) => ({ label: v.label, value: v.value }));
            }
        } catch (e) {
            // combobox stays empty on failure; not critical to dispatch flow
        }
    }

    disconnectedCallback() {
        this._connected = false;
    }

    // ------------------------------------------------------------------ load

    async loadRecord() {
        const sequence = ++this._loadSequence;
        this.state = STATE.LOADING;
        this.errorMessage = undefined;
        this.request = undefined;
        if (!this._reqName) {
            this.state = STATE.NOT_FOUND;
            return;
        }
        try {
            const rec = await findRequestByName({ reqName: this._reqName });
            if (sequence !== this._loadSequence) {
                return;
            }
            if (!rec) {
                this.state = STATE.NOT_FOUND;
                return;
            }
            this.request = rec;
            this.trackingLink = rec.Tracking_Link__c || '';
            this.dispatchDate = rec.Dispatch_Due_Date__c || undefined;
            this.trackingNumber = rec.Tracking_Number__c || '';
            this.courier = rec.Courier_Service_Provider__c || '';
            if (CANCELLED_STATUSES.includes(rec.Status__c)) {
                this.state = STATE.CANCELLED;
            } else if (DISPATCHED_STATUSES.includes(rec.Status__c)) {
                this.state = STATE.ALREADY_DISPATCHED;
            } else {
                this.state = STATE.FORM;
            }
        } catch (error) {
            if (sequence === this._loadSequence) {
                this.errorMessage = reduceErrors(error);
                this.state = STATE.ERROR;
            }
        }
    }

    // ------------------------------------------------------------------ handlers

    handleDispatchAgain() {
        this.state = STATE.FORM;
    }

    handleTrackingLinkChange(event) {
        this.trackingLink = event.target.value;
    }
    handleDispatchDateChange(event) {
        this.dispatchDate = event.target.value;
    }
    handleTrackingNumberChange(event) {
        this.trackingNumber = event.target.value;
    }
    handleCourierChange(event) {
        this.courier = event.target.value;
    }

    async handleConfirmDispatch() {
        if (!this.trackingLink || !this.dispatchDate) {
            this.showToast('Missing details', 'Tracking Link and Dispatch Due Date are required.', 'error');
            return;
        }
        this.isSaving = true;
        this.errorMessage = undefined;
        try {
            const emailWarning = await saveDispatchDetails({
                recordId: this.request.Id,
                trackingLink: this.trackingLink,
                dispatchDate: this.dispatchDate,
                courier: this.courier,
                trackingNumber: this.trackingNumber
            });
            if (emailWarning) {
                this.showToast('Dispatch saved', emailWarning, 'warning');
                this.errorMessage = emailWarning;
            } else {
                this.showToast('Dispatch confirmed', `Dispatch confirmed for ${this.request.Name}. Email sent to contact.`, 'success');
            }
            this.state = STATE.SUCCESS;
        } catch (error) {
            this.errorMessage = reduceErrors(error);
            this.showToast('Save failed', this.errorMessage, 'error');
            this.state = STATE.ERROR;
        } finally {
            this.isSaving = false;
        }
    }

    showToast(title, message, variant) {
        // Toasts are not always rendered inside the Outlook pane; inline state is the primary feedback.
        try {
            this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
        } catch (e) {
            // ignore - no toast container in this host
        }
    }

    // ------------------------------------------------------------------ view getters

    get isLoading() {
        return this.state === STATE.LOADING;
    }
    // Only say "not found" when the subject names a Sample Request; other emails show nothing.
    get isNotFound() {
        return this.state === STATE.NOT_FOUND && !!this._reqName;
    }
    get isAlreadyDispatched() {
        return this.state === STATE.ALREADY_DISPATCHED;
    }
    get isCancelled() {
        return this.state === STATE.CANCELLED;
    }
    get cancelledMessage() {
        const r = this.request || {};
        const status = r.Status__c === 'Void' ? 'void' : 'cancelled';
        return `${r.Name || 'This sample request'} is ${status}, so it can't be dispatched.`;
    }
    get previousDispatchDate() {
        return formatDate(this.request ? this.request.Dispatch_Due_Date__c : undefined);
    }
    get isForm() {
        return this.state === STATE.FORM;
    }
    get isSuccess() {
        return this.state === STATE.SUCCESS;
    }
    get isError() {
        return this.state === STATE.ERROR;
    }
    get canSave() {
        return !!this.trackingLink && !!this.dispatchDate && !this.isSaving;
    }
    get saveDisabled() {
        return !this.canSave;
    }
    get productName() {
        return this.request && this.request.Product__r ? this.request.Product__r.Name : '';
    }
    get customerName() {
        return this.request && this.request.Account__r ? this.request.Account__r.Name : '';
    }
    get deliveryAddress() {
        if (!this.request) {
            return '';
        }
        const r = this.request;
        return [
            r.Street_House_Number__c,
            r.Street_2__c,
            r.Street_3__c,
            r.City__c,
            r.Postal_Code__c,
            r.Region__c,
            r.Country__c
        ]
            .filter((p) => p && String(p).trim())
            .join(', ');
    }
    get successMessage() {
        const name = this.request ? this.request.Name : '';
        return `Dispatch confirmed for ${name}. Confirmation email sent to requester.`;
    }
}