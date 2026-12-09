import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getFormConfig from '@salesforce/apex/WebsiteInquiryLeadController.getFormConfig';
import parseInquiry from '@salesforce/apex/WebsiteInquiryLeadController.parseInquiry';
import createLead from '@salesforce/apex/WebsiteInquiryLeadController.createLead';
// Pipe-delimited ("|AN|AS|...|") KAM_Country codes that are not active standard countries.
import COUNTRY_CODES_NOT_IN_PICKLIST from '@salesforce/label/c.Country_Codes_Not_In_Country_Picklist';

// Outlook/Gmail integration email application pane (lightning__Inbox) component.
// The platform supplies the open email through the subject / messageBody @api properties.
// Parsing and Lead creation happen in WebsiteInquiryLeadController; every
// website-specific label/mapping lives in Website_Inquiry_Mapping__mdt.
// Reject never calls the server - nothing is written.

// Sample Request emails belong to the sampleRequestDispatch component in the same pane.
const SAMPLE_REQUEST_PATTERN = /sample request required/i;

const STATE = {
    LOADING: 'loading',
    NOT_INQUIRY: 'notInquiry',
    FORM: 'form',
    DUPLICATES: 'duplicates',
    SUCCESS: 'success',
    REJECTED: 'rejected',
    ERROR: 'error'
};

const EMPTY_LEAD = {
    firstName: '',
    lastName: '',
    company: '',
    email: '',
    mobile: '',
    phone: '',
    lob: '',
    leadType: '',
    country: '',
    description: '',
    website: '',
    city: '',
    requiredQuantity: '',
    interestedIn: ''
};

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

export default class WebsiteInquiryToLead extends LightningElement {
    _subject;
    _messageBody;
    _parseQueued = false;
    _parseSequence = 0;
    _connected = false;

    state = STATE.LOADING;
    isSaving = false;
    errorMessage;
    formConfig;
    configError;
    lead = { ...EMPTY_LEAD };
    lobRaw;
    showPhone = false;
    targetsPresent = [];
    siteSource;
    rejectedLead;
    duplicates = [];
    hiddenDuplicateCount = 0;
    canCreateAnyway = false;
    leadUrl;
    leadAccessible = false;
    ownerName;

    // ------------------------------------------------------------------ platform inputs

    @api
    get subject() {
        return this._subject;
    }
    set subject(value) {
        this._subject = value;
        this.queueParse();
    }

    @api
    get messageBody() {
        return this._messageBody;
    }
    set messageBody(value) {
        this._messageBody = value;
        this.queueParse();
    }

    connectedCallback() {
        this._connected = true;
        this.queueParse();
    }

    disconnectedCallback() {
        this._connected = false;
    }

    @wire(getFormConfig)
    wiredConfig({ data, error }) {
        if (data) {
            this.formConfig = data;
            this.configError = undefined;
            this.applyDefaults();
        } else if (error) {
            this.configError = reduceErrors(error);
        }
    }

    // ------------------------------------------------------------------ parsing

    // subject and messageBody arrive as separate property sets; batch them into one call.
    queueParse() {
        if (this._parseQueued || !this._connected) {
            return;
        }
        this._parseQueued = true;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        Promise.resolve().then(() => {
            this._parseQueued = false;
            this.parseEmail();
        });
    }

    async parseEmail() {
        const sequence = ++this._parseSequence;
        this.resetOutcome();
        if ((!this._subject && !this._messageBody) || SAMPLE_REQUEST_PATTERN.test(this._subject || '')) {
            this.state = STATE.NOT_INQUIRY;
            return;
        }
        this.state = STATE.LOADING;
        try {
            const parsed = await parseInquiry({ subject: this._subject || '', body: this._messageBody || '' });
            if (sequence !== this._parseSequence) {
                return; // a newer email was opened meanwhile
            }
            if (!parsed || !parsed.isWebsiteInquiry) {
                this.state = STATE.NOT_INQUIRY;
                return;
            }
            this.lobRaw = parsed.lobRaw;
            this.showPhone = !!parsed.phone;
            this.targetsPresent = parsed.targetsPresent || [];
            this.siteSource = parsed.siteSource;
            this.lead = {
                ...EMPTY_LEAD,
                firstName: parsed.firstName || '',
                lastName: parsed.lastName || '',
                company: parsed.company || '',
                email: parsed.email || '',
                mobile: parsed.mobile || '',
                phone: parsed.phone || '',
                lob: parsed.lob || '',
                country: parsed.country || '',
                description: parsed.description || '',
                website: parsed.website || '',
                city: parsed.city || '',
                requiredQuantity: parsed.requiredQuantity || '',
                interestedIn: parsed.lobRaw || ''
            };
            this.applyDefaults();
            this.state = STATE.FORM;
        } catch (error) {
            if (sequence === this._parseSequence) {
                this.errorMessage = reduceErrors(error);
                this.state = STATE.ERROR;
            }
        }
    }

    // Country defaults to USA (getFormConfig) when the email gave none.
    applyDefaults() {
        if (this.formConfig && !this.lead.country && this.formConfig.defaultCountry) {
            this.lead = { ...this.lead, country: this.formConfig.defaultCountry };
        }
    }

    resetOutcome() {
        this.errorMessage = undefined;
        this.duplicates = [];
        this.hiddenDuplicateCount = 0;
        this.canCreateAnyway = false;
        this.leadUrl = undefined;
        this.leadAccessible = false;
        this.ownerName = undefined;
        this.rejectedLead = undefined;
        this.isSaving = false;
    }

    // ------------------------------------------------------------------ form

    handleFieldChange(event) {
        const field = event.target.dataset.field;
        const value = event.detail ? event.detail.value : event.target.value;
        this.lead = { ...this.lead, [field]: value };
    }

    validateForm() {
        const inputs = [...this.template.querySelectorAll('[data-field]')];
        return inputs.reduce((valid, input) => {
            if (typeof input.reportValidity === 'function') {
                return input.reportValidity() && valid;
            }
            return valid;
        }, true);
    }

    handleAccept() {
        this.errorMessage = undefined;
        if (!this.validateForm()) {
            this.errorMessage = 'Please complete the highlighted fields.';
            return;
        }
        this.saveLead(false);
    }

    handleCreateAnyway() {
        this.saveLead(true);
    }

    handleCancelDuplicates() {
        this.duplicates = [];
        this.hiddenDuplicateCount = 0;
        this.canCreateAnyway = false;
        this.errorMessage = undefined;
        this.state = STATE.FORM;
    }

    async saveLead(allowDuplicate) {
        // Tie the response to the email it was sent for - the user may open another email meanwhile.
        const sequence = this._parseSequence;
        this.isSaving = true;
        try {
            const result = await createLead({ leadJson: JSON.stringify(this.lead), allowDuplicate });
            if (sequence !== this._parseSequence) {
                return;
            }
            if (result.success) {
                this.leadUrl = result.leadUrl;
                this.leadAccessible = result.leadAccessible === true;
                this.ownerName = result.ownerName;
                this.duplicates = [];
                this.hiddenDuplicateCount = 0;
                this.state = STATE.SUCCESS;
                this.showToast('Lead created', this.successMessage, 'success');
                return;
            }
            if (result.duplicateDetected) {
                const duplicates = result.duplicates || [];
                this.duplicates = duplicates.map((d) => ({ ...d, displayCompany: d.company || '—', displayEmail: d.email || '—' }));
                this.hiddenDuplicateCount = result.hiddenDuplicateCount || 0;
                this.canCreateAnyway = result.canCreateAnyway === true;
                this.errorMessage = result.errorMessage;
                this.state = STATE.DUPLICATES;
                return;
            }
            this.errorMessage = result.errorMessage || 'The Lead could not be created.';
            this.state = STATE.FORM;
        } catch (error) {
            if (sequence === this._parseSequence) {
                this.errorMessage = reduceErrors(error);
            }
        } finally {
            if (sequence === this._parseSequence) {
                this.isSaving = false;
            }
        }
    }

    handleReject() {
        this.rejectedLead = { ...this.lead };
        this.lead = { ...EMPTY_LEAD };
        this.errorMessage = undefined;
        this.state = STATE.REJECTED;
    }

    handleUndoReject() {
        this.lead = { ...(this.rejectedLead || EMPTY_LEAD) };
        this.rejectedLead = undefined;
        this.state = STATE.FORM;
    }

    handleRetry() {
        this.parseEmail();
    }

    showToast(title, message, variant) {
        // Toasts are not always rendered inside the Outlook pane; the inline state is the primary feedback.
        try {
            this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
        } catch (e) {
            // ignore - no toast container in this host
        }
    }

    // ------------------------------------------------------------------ view getters

    get isLoading() {
        return this.state === STATE.LOADING || this.isSaving;
    }
    get isVisible() {
        return this.state !== STATE.NOT_INQUIRY;
    }
    get isForm() {
        return this.state === STATE.FORM;
    }
    get isDuplicates() {
        return this.state === STATE.DUPLICATES;
    }
    get isSuccess() {
        return this.state === STATE.SUCCESS;
    }
    get isRejected() {
        return this.state === STATE.REJECTED;
    }
    get isError() {
        return this.state === STATE.ERROR;
    }
    get isFormReady() {
        return this.isForm && !!this.formConfig;
    }
    get isFormWaitingForConfig() {
        return this.isForm && !this.formConfig && !this.configError;
    }
    get lobOptions() {
        return this.formConfig ? this.formConfig.lobOptions : [];
    }
    get leadTypeOptions() {
        return this.formConfig ? this.formConfig.leadTypeOptions : [];
    }
    get countryOptions() {
        return this.formConfig ? this.formConfig.countryOptions : [];
    }
    get leadSourceLabel() {
        return this.formConfig ? this.formConfig.leadSource : 'Website';
    }
    get showLobHint() {
        return !!this.lobRaw && !this.lead.lob;
    }
    get lobHint() {
        return `Website value "${this.lobRaw}" has no mapping - please select a Line of Business.`;
    }
    get hasHiddenDuplicates() {
        // With no visible match the server already explains it in errorMessage.
        return this.hiddenDuplicateCount > 0 && this.duplicates.length > 0;
    }
    get hasVisibleDuplicates() {
        return this.duplicates.length > 0;
    }
    get successMessage() {
        return `Lead created and assigned to ${this.ownerName || 'the responsible team'}.`;
    }
    get leadLinkLabel() {
        return this.leadAccessible
            ? 'Open the Lead in Salesforce'
            : 'Open the Lead in Salesforce (you may not have access after assignment)';
    }
    // Country__c values that are not standard countries; Lead assignment then falls back to the user's country.
    get showCountryWarning() {
        const country = this.lead.country;
        return !!country && (COUNTRY_CODES_NOT_IN_PICKLIST || '').toUpperCase().includes(`|${country.toUpperCase()}|`);
    }
    get hiddenDuplicateText() {
        const n = this.hiddenDuplicateCount;
        return `${n} more possible duplicate${n === 1 ? '' : 's'} you do not have access to.`;
    }
    get duplicateHeading() {
        const n = this.duplicates.length + this.hiddenDuplicateCount;
        if (n === 0) {
            return 'Possible duplicate found';
        }
        return `${n} possible duplicate${n === 1 ? '' : 's'} found`;
    }
    get disableActions() {
        return this.isSaving;
    }
    // Show a net-new field only when the detected site actually sent it (or the user already typed something).
    get showWebsite() {
        return this.targetsPresent.includes('Website') || !!this.lead.website;
    }
    get showCity() {
        return this.targetsPresent.includes('City') || !!this.lead.city;
    }
    get showRequiredQuantity() {
        return this.targetsPresent.includes('Required_Quantity__c') || !!this.lead.requiredQuantity;
    }
    get showInterestedIn() {
        return !!this.lead.interestedIn;
    }
}