/**
 * salesAreaPartnerFunctions.js
 * Partner Functions list on the Sales Area page (Related tab). Replaces the standard related list so the
 * New button can open the partnerFunctionModal popup directly - the standard list could only reach a
 * popup through a URL button + Aura quick action, which never finished loading.
 */
import { LightningElement, api, wire } from 'lwc';
import { getRelatedListRecords } from 'lightning/uiRelatedListApi';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import PartnerFunctionModal from 'c/partnerFunctionModal';

const COLUMNS = [
    { label: 'Partner Function No.', fieldName: 'recordUrl', type: 'url',
        typeAttributes: { label: { fieldName: 'name' }, target: '_self' } },
    { label: 'Business Partner', fieldName: 'businessPartnerUrl', type: 'url',
        typeAttributes: { label: { fieldName: 'businessPartnerName' }, target: '_self' } },
    { label: 'Partner Function', fieldName: 'partnerFunction' },
    { label: 'SAP partner synced', fieldName: 'sapPartnerSynced', type: 'boolean' }
];

export default class SalesAreaPartnerFunctions extends LightningElement {

    // Sales Area record the page shows
    @api recordId;

    columns = COLUMNS;
    rows = [];
    error;
    wiredResult;

    @wire(getRelatedListRecords, {
        parentRecordId: '$recordId',
        relatedListId: 'Partner_Functions__r',
        fields: [
            'Partner_Function__c.Name',
            'Partner_Function__c.Business_Partner__c',
            'Partner_Function__c.Business_Partner__r.Name',
            'Partner_Function__c.Partner_Function__c'
        ],
        // optional: users without access to the flag still see the list
        optionalFields: ['Partner_Function__c.SAP_Partner_Synced__c'],
        sortBy: ['Partner_Function__c.Name'],
        pageSize: 200
    })
    wiredPartnerFunctions(result) {
        this.wiredResult = result;
        if (result.data) {
            this.rows = result.data.records.map(record => {
                const fields = record.fields;
                const businessPartnerId = fields.Business_Partner__c.value;
                return {
                    id: record.id,
                    name: fields.Name.value,
                    recordUrl: `/lightning/r/Partner_Function__c/${record.id}/view`,
                    businessPartnerName: fields.Business_Partner__r?.value?.fields?.Name?.value,
                    businessPartnerUrl: businessPartnerId ? `/lightning/r/Account/${businessPartnerId}/view` : undefined,
                    // displayValue = picklist label, e.g. "SH - Ship-to party"
                    partnerFunction: fields.Partner_Function__c.displayValue ?? fields.Partner_Function__c.value,
                    sapPartnerSynced: fields.SAP_Partner_Synced__c?.value === true
                };
            });
            this.error = undefined;
        } else if (result.error) {
            this.rows = [];
            this.error = result.error.body?.message ?? 'Partner functions could not be loaded.';
        }
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get cardTitle() {
        return `Partner Functions (${this.rows.length})`;
    }

    async handleNew() {
        const result = await PartnerFunctionModal.open({ size: 'medium', label: 'New Partner Function', salesAreaId: this.recordId });
        if (result?.id) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Success',
                message: 'Partner Function created',
                variant: 'success'
            }));
            await refreshApex(this.wiredResult);
        }
    }
}