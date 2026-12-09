import { LightningElement, api, wire } from 'lwc';
import getQuoteLineItemsFromStep from '@salesforce/apex/QuoteLineItemsController.getQuoteLineItemsFromStep';

const COLUMNS = [
    {
        label: 'Product',
        fieldName: 'productUrl',
        type: 'url',
        typeAttributes: {
            label: { fieldName: 'productName' }, // Display the product name as link text
            target: '_blank' // Open link in a new tab
        }
    },
    { label: 'Quantity', fieldName: 'Quantity', type: 'number' },
    { label: 'Standard Price/ 1000 Pcs', fieldName: 'Standard_Price_1000_Pcs__c', type: 'currency' },
    { label: 'Base Price PGL (Referential)', fieldName: 'Base_Price_PGL__c', type: 'currency' },
    { label: 'Base Price PGL (Quoted)', fieldName: 'Base_Price_PGL_Quoted__c', type: 'currency' },
    { label: 'Final Price (Quoted)', fieldName: 'Final_Price_Quoted__c', type: 'currency' }
];

export default class ShowQuoteLineItemTable extends LightningElement {
    @api recordId; // This should be the ProcessInstanceStep record ID
    quoteLineItems = [];
    columns = COLUMNS;

    @wire(getQuoteLineItemsFromStep, { processInstanceStepId: '$recordId' })
    wiredQuoteLineItems({ error, data }) {
        if (data) {
            this.quoteLineItems = data.map(item => ({
                ...item,
                productName: item.Product2.Name,
                productUrl: `/lightning/r/Product2/${item.Product2.Id}/view` // Construct the URL
            }));
        } else if (error) {
            console.error('Error fetching quote line items:', error);
        }
    }
}