public class QuoteLineItemHandler implements TriggerAction.BeforeInsert {
    
     public static void beforeInsert(List<QuoteLineItem> listOfnewQLIs){
        preventProductAddition(listOfnewQLIs);
    }
    /*public static void syncQuoteLineItems(List<QuoteLineItem> newQLIs, Map<Id,QuoteLineItem> oldMap) {
        Set<Id> quoteIds = new Set<Id>();
        if(oldMap == null){
            for (QuoteLineItem qliRec: newQLIs) {
                if (qliRec.QuoteId != null) {
                    quoteIds.add(qliRec.QuoteId);                                  
                }
            }
        }
        
        if(oldMap != null && !newQLIs.isEmpty()){
            for (QuoteLineItem qli: newQLIs) {
                if (qli.QuoteId != null && (qli.Cost_Price_Per_1000_Pieces__c != oldMap.get(qli.Id).Cost_Price_Per_1000_Pieces__c  || 
                                            qli.Plant__c != oldMap.get(qli.Id).Plant__c || qli.Sales_Price__c != oldMap.get(qli.Id).Sales_Price__c || 
                                            qli.Pallet_Charge__c !=  oldMap.get(qli.Id).Pallet_Charge__c || qli.Pallet_Type__c  != oldMap.get(qli.Id).Pallet_Type__c)) {
                                                quoteIds.add(qli.QuoteId);                                  
                                            }
            }
        }
        
        List<Quote> quoteList = new  List<Quote>();
        
        if (!quoteIds.isEmpty()) {
            quoteList = [SELECT Id, OpportunityId,IsSyncing  FROM Quote WHERE IsSyncing= TRUE AND Id IN :quoteIds]; 
        }
        List<OpportunityLineItem> olisToUpdate = new List<OpportunityLineItem>();
        IF(!quoteList.isEmpty()){
            for (QuoteLineItem qli : newQLIs) {
                if(qli.OpportunityLineItemId != null){
                OpportunityLineItem oli = new OpportunityLineItem();
                oli.Id = qli.OpportunityLineItemId;
                oli.Cost_Price_Per_1000_Pieces__c = qli.Cost_Price_Per_1000_Pieces__c;
                oli.Sales_Price__c = qli.Sales_Price__c;
                oli.Plant__c = qli.Plant__c;
                oli.Pallet_Charge__c = qli.Pallet_Charge__c;
                oli.Pallet_Type__c = qli.Pallet_Type__c;
                olisToUpdate.add(oli);
                }
            } 
        }
        system.debug('olisToUpdate before update ser-->'+JSON.serialize(olisToUpdate));
        if (!olisToUpdate.isEmpty()) {
              update olisToUpdate;
        }
    }
    */
    public static void preventProductAddition(List<QuoteLineItem> quoteLineItems) {
        // List of restricted statuses
        Set<String> restrictedStatuses = new Set<String>{
            'Costing Pricing Approved',
            'Presented to Customer',
            'Customer Accepted',
            'Customer Denied'
        };

        // Fetch the related quotes
        Set<Id> quoteIds = new Set<Id>();
        for (QuoteLineItem qli : quoteLineItems) {
            quoteIds.add(qli.QuoteId);
        }

        // Ensure there are quote IDs to query
        if (!quoteIds.isEmpty()) {
            Map<Id, Quote> quotes = new Map<Id, Quote>([
                SELECT Id, Status FROM Quote WHERE Id IN :quoteIds
            ]);

            // Check the status of each quote
            for (QuoteLineItem qli : quoteLineItems) {
                Quote relatedQuote = quotes.get(qli.QuoteId);
                if (relatedQuote != null && restrictedStatuses.contains(relatedQuote.Status)) {
                    qli.addError('You cannot add products to this quote because its status is closed.');
                }
            }
        }
    }

}