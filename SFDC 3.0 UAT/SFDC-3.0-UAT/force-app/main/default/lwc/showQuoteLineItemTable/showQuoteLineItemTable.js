// this is working for Approval Request object

import { LightningElement, api, wire } from 'lwc';
import getQuoteLineItemsFromApprovalRequest from '@salesforce/apex/QuoteLineItemsController.getQuoteLineItemsFromApprovalRequest';

const COLUMNS = [
    {
        label: 'Product',
        fieldName: 'productUrl',
        type: 'url',
        typeAttributes: {
            label: { fieldName: 'productName' },
            target: '_blank'
        }
    },
    { label: 'Quantity', fieldName: 'Quantity', type: 'number' },
    { label: 'Standard Price/ 1000 Pcs', fieldName: 'Standard_Price_1000_Pcs__c', type: 'currency' },
    { label: 'Base Price PGL (Referential)', fieldName: 'Base_Price_PGL__c', type: 'currency' },
    { label: 'Base Price PGL (Quoted)', fieldName: 'Base_Price_PGL_Quoted__c', type: 'currency' },
    { label: 'Final Price (Quoted)', fieldName: 'Final_Price_Quoted__c', type: 'currency' }
];

export default class ShowQuoteLineItemTable extends LightningElement {
    @api recordId; // This is the ApprovalRequest record ID
    quoteLineItems = [];
    columns = COLUMNS;

    @wire(getQuoteLineItemsFromApprovalRequest, { approvalRequestId: '$recordId' })
    wiredQuoteLineItems({ error, data }) {
        if (data) {
            this.quoteLineItems = data.map(item => ({
                ...item,
                productName: item.Product2.Name,
                productUrl: `/lightning/r/Product2/${item.Product2.Id}/view`
            }));
            console.log('Fetched Quote Line Items:', JSON.stringify(this.quoteLineItems));
        } else if (error) {
            console.error('Error fetching quote line items:', error);
        }
    }
}