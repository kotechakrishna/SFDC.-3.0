import LightningModal from 'lightning/modal';
import { api } from 'lwc';

/**
 * "New Partner Function" popup. Opened by the salesAreaPartnerFunctions list's New button (Sales Area preset)
 * and by the partnerFunctionCreate New override (Partner Functions tab, or an Account related list with the
 * Business Partner preset). Without a preset Sales Area the user picks one.
 * Business Partner uses lightning-record-picker: accounts with a SAP code only, searchable by name
 * or SAP code, and no "New Account" option.
 *
 * open({ salesAreaId, businessPartnerId }) resolves to { id } of the new record when saved, otherwise to
 * undefined (Cancel, Esc, backdrop or the header's close button).
 */
export default class PartnerFunctionModal extends LightningModal {

    // Sales Area the partner function is created for; empty = picked in the popup
    @api salesAreaId;

    // Optional preset Business Partner (Account)
    @api businessPartnerId;

    selectedSalesAreaId;
    selectedBusinessPartnerId;
    isSaving = false;

    salesAreaDisplayInfo = {
        additionalFields: ['Sales_Org__c', 'Distribution_Channel__c', 'Division__c']
    };

    businessPartnerFilter = {
        criteria: [{ fieldPath: 'AccountNumber', operator: 'ne', value: null }]
    };

    businessPartnerDisplayInfo = {
        additionalFields: ['AccountNumber']
    };

    businessPartnerMatchingInfo = {
        primaryField: { fieldPath: 'Name' },
        additionalFields: [{ fieldPath: 'AccountNumber' }]
    };

    connectedCallback() {
        this.selectedBusinessPartnerId = this.businessPartnerId;
    }

    handleSalesAreaChange(event) {
        this.selectedSalesAreaId = event.detail.recordId;
    }

    handleBusinessPartnerChange(event) {
        this.selectedBusinessPartnerId = event.detail.recordId;
    }

    handleSave() {
        const inputs = [
            this.template.querySelector('lightning-input-field[data-id="partnerFunction"]'),
            this.template.querySelector('lightning-record-picker[data-id="businessPartner"]'),
            this.template.querySelector('lightning-record-picker[data-id="salesArea"]')
        ].filter(input => input);
        // Run every check so all missing fields are highlighted at once
        const valid = inputs.map(input => input.reportValidity()).every(Boolean);
        if (!valid) {
            return;
        }
        this.isSaving = true;
        this.disableClose = true;
        this.template.querySelector('lightning-record-edit-form').submit({
            Sales_Area__c: this.salesAreaId || this.selectedSalesAreaId,
            Partner_Function__c: inputs[0].value,
            Business_Partner__c: this.selectedBusinessPartnerId
        });
    }

    handleSuccess(event) {
        this.isSaving = false;
        this.disableClose = false;
        this.close({ id: event.detail.id });
    }

    handleError() {
        // lightning-messages renders the error details
        this.isSaving = false;
        this.disableClose = false;
    }

    handleCancel() {
        this.close();
    }
}