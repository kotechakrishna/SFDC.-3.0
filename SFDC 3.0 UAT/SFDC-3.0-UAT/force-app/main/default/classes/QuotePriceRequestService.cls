public class QuotePriceRequestService {
    public static String buildRequest(String quoteId) {
        // Fetch the quote and related line items
        Quote quote = [
            SELECT Id, Name, Order_Type__c, Sales_Org__c, Sales_Group__c, Sales_Office__c, Distributor_Channel__c, Division__c, Sold_to__c, Ship_To_Party__r.AccountNumber, Inco_Location__c, Inco_Term__c, Payment_Terms__c, 
                   (SELECT Id, Product2.ProductCode, Quantity, Plant__c, Storage_location__c, Shipping_point__c, Product2.QuantityUnitOfMeasure FROM QuoteLineItems)
            FROM Quote
            WHERE Id = :quoteId
        ];

        // Prepare the list of line items
        List<QuotePiceRequestWrapper.QuoteLineItem> lineItems = new List<QuotePiceRequestWrapper.QuoteLineItem>();

        for (QuoteLineItem qli : quote.QuoteLineItems) {
            lineItems.add(
                new QuotePiceRequestWrapper.QuoteLineItem(qli)
            );
        }

        // Create the SAPPriceRequest object
        QuotePiceRequestWrapper request = new QuotePiceRequestWrapper(quote, lineItems);

        // Serialize the request to JSON
        String jsonPayload = JSON.serialize(request);
        System.debug('Generated JSON Payload: ' + jsonPayload);

        return jsonPayload;
    }

}