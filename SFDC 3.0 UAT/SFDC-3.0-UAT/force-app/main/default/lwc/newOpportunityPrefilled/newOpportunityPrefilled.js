/**
 * newOpportunityPrefilled (opp-10/11/03/24)
 * Hidden component on the Branch and Entity Account record pages. The "New" list button on the Account's
 * Opportunities related list (Opportunity.New_Opportunity_Prefilled) reloads the Account page with
 * ?c__newOpportunity=true; this component then reads the customer master defaults for the Account
 * (OpportunityDefaultsController.getDefaults) and opens the STANDARD New Opportunity popup over the Account,
 * already filled with them (record type picker first when the user has several). The navigation replaces the
 * history entry, so Back / Cancel don't reopen the popup. Same pattern as salesAreaModalInvoker.
 * Values are not refreshed if the user changes the Account inside the popup; Opportunity_Before_Save still
 * fills blanks and re-picks a Sales Area that doesn't belong to the chosen Account on save.
 */
import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference, NavigationMixin } from 'lightning/navigation';
import { encodeDefaultFieldValues } from 'lightning/pageReferenceUtils';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDefaults from '@salesforce/apex/OpportunityDefaultsController.getDefaults';

// Apex Defaults property -> Opportunity field
const FIELD_MAP = [
    ['accountId', 'AccountId'],
    ['parentAccountId', 'Account__c'],
    ['salesAreaId', 'Sales_Area__c'],
    ['salesOrg', 'Sales_Org__c'],
    ['channel', 'Distributor_Channel_SAP__c'],
    ['division', 'Division__c'],
    ['paymentTerms', 'Payment_Terms__c'],
    ['incoTerms', 'Inco_Terms__c'],
    ['storageTerms', 'Storage_Terms_SAP__c'],
    ['lob', 'LoB__c'],
    ['palletHeight', 'Pallet_Height__c'],
    ['purchaseOrderType', 'Purchase_Order_Type__c'],
    ['orderType', 'Order_Type__c'],
    ['soldTo', 'Sold_to_Party__c'],
    ['billTo', 'Bill_to_Party__c'],
    ['shipTo', 'Ship_to_Party__c']
];

export default class NewOpportunityPrefilled extends NavigationMixin(LightningElement) {
    @api recordId;

    // Guards against opening twice when the page reference fires again
    isOpening = false;

    @wire(CurrentPageReference)
    handlePageReference(pageRef) {
        if (pageRef?.state?.c__newOpportunity === 'true' && !this.isOpening && this.recordId) {
            this.openNewOpportunity();
        }
    }

    async openNewOpportunity() {
        this.isOpening = true;
        let values = { AccountId: this.recordId };
        try {
            const defaults = await getDefaults({ accountId: this.recordId, recordTypeId: null });
            values = {};
            FIELD_MAP.forEach(([property, apiName]) => {
                const value = defaults ? defaults[property] : null;
                if (value !== null && value !== undefined && value !== '') {
                    values[apiName] = value;
                }
            });
            if (!values.AccountId) {
                values.AccountId = this.recordId;
            }
        } catch (error) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Customer defaults could not be loaded',
                    message: error?.body?.message || 'They will be filled when you save.',
                    variant: 'warning'
                })
            );
        }
        try {
            this[NavigationMixin.Navigate](
                {
                    type: 'standard__objectPage',
                    attributes: { objectApiName: 'Opportunity', actionName: 'new' },
                    state: {
                        defaultFieldValues: encodeDefaultFieldValues(values),
                        useRecordTypeCheck: '1',
                        navigationLocation: 'RELATED_LIST',
                        backgroundContext: `/lightning/r/Account/${this.recordId}/view`
                    }
                },
                true
            );
        } finally {
            this.isOpening = false;
        }
    }
}