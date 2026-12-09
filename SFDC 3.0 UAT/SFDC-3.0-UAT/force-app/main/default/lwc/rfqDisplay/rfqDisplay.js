import { LightningElement, api, wire } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import SAP_RFQ_FIELD from '@salesforce/schema/Opportunity.SAP_RFQ_Number__c';

const BASE_URL = 'https://qawdfiori.pgpfirst.com/sap/bc/ui2/flp?saml2=disabled&sap-client=500&sap-language=EN#ZRFQ03_SEM-display';

export default class RfqDisplay extends LightningElement {
    @api recordId;

    @wire(getRecord, { recordId: '$recordId', fields: [SAP_RFQ_FIELD] })
    wiredOpp({ data }) {
        if (data) {
            const rfq = getFieldValue(data, SAP_RFQ_FIELD);
            if (!rfq) {
                this.dispatchEvent(new ShowToastEvent({
                    title: 'No RFQ Found',
                    message: 'No SAP RFQ Number is linked to this Opportunity. Create an RFQ first.',
                    variant: 'warning'
                }));
            } else {
                window.open(`${BASE_URL}?P_RFQ=${rfq}`, '_blank');
            }
            this.dispatchEvent(new CloseActionScreenEvent());
        }
    }
}