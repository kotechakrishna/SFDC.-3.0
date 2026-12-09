/**
 * partnerFunctionCreate.js
 * New button override for Partner_Function__c, launched by the partnerFunctionNewOverride Aura wrapper.
 * Opens the same partnerFunctionModal popup as the Sales Area Partner Functions list. Sales Area or
 * Business Partner is preset when New is clicked on a Sales Area / Account related list.
 * Afterwards it navigates back to that parent record, or (from the Partner Functions tab) to the new record
 * when saved and to the list view when cancelled.
 */
import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import PartnerFunctionModal from 'c/partnerFunctionModal';

const SALES_AREA_OBJECT = 'Sales_Area__c';
const PARTNER_FUNCTION_OBJECT = 'Partner_Function__c';

export default class PartnerFunctionCreate extends NavigationMixin(LightningElement) {

    // Parent Sales Area from the override context; empty when New is clicked outside a Sales Area
    @api salesAreaId;

    // Parent Account from the override context (Account related list); empty otherwise
    @api businessPartnerId;

    connectedCallback() {
        this.openModal();
    }

    async openModal() {
        const result = await PartnerFunctionModal.open({
            size: 'medium',
            label: 'New Partner Function',
            salesAreaId: this.salesAreaId,
            businessPartnerId: this.businessPartnerId
        });
        if (result?.id) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Success',
                message: 'Partner Function created',
                variant: 'success'
            }));
        }
        if (this.salesAreaId) {
            this._navigateToRecord(this.salesAreaId, SALES_AREA_OBJECT);
        } else if (this.businessPartnerId) {
            this._navigateToRecord(this.businessPartnerId, 'Account');
        } else if (result?.id) {
            this._navigateToRecord(result.id, PARTNER_FUNCTION_OBJECT);
        } else {
            // replace = true so Back doesn't reopen the popup
            this[NavigationMixin.Navigate]({
                type: 'standard__objectPage',
                attributes: { objectApiName: PARTNER_FUNCTION_OBJECT, actionName: 'list' },
                state: { filterName: 'Recent' }
            }, true);
        }
    }

    _navigateToRecord(recordId, objectApiName) {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId, objectApiName, actionName: 'view' }
        }, true);
    }
}