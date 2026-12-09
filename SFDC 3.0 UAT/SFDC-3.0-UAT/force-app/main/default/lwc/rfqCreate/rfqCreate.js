import { LightningElement, api, wire } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import SAP_RFQ_FIELD from '@salesforce/schema/Opportunity.SAP_RFQ_Number__c';
import SALES_ORG_FIELD from '@salesforce/schema/Opportunity.Sales_Org__c';
import DIVISION_FIELD from '@salesforce/schema/Opportunity.Division__c';

const BASE_URL = 'https://qawdfiori.pgpfirst.com/sap/bc/ui2/flp?saml2=disabled&sap-client=500&sap-language=EN#ZRFQ01_SEM-display';

export default class RfqCreate extends LightningElement {
    @api recordId;

    @wire(getRecord, { recordId: '$recordId', fields: [SAP_RFQ_FIELD, SALES_ORG_FIELD, DIVISION_FIELD] })
    wiredOpp({ data }) {
        if (data) {
            const rfq = getFieldValue(data, SAP_RFQ_FIELD);
            if (rfq) {
                this.dispatchEvent(new ShowToastEvent({
                    title: 'RFQ Already Exists',
                    message: `RFQ ${rfq} is already linked to this Opportunity. Use Update or Display RFQ instead.`,
                    variant: 'warning'
                }));
            } else {
                const salesOrg = getFieldValue(data, SALES_ORG_FIELD) || '';
                const division = getFieldValue(data, DIVISION_FIELD) || '';
                const params = `?P_VKORG=${salesOrg}&P_SPART=${division}`;
                window.open(BASE_URL + params, '_blank');
            }
            this.dispatchEvent(new CloseActionScreenEvent());
        }
    }
}