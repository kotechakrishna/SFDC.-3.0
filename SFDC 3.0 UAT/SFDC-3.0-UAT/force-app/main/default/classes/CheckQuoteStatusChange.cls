public without sharing class CheckQuoteStatusChange implements TriggerAction.BeforeUpdate{
    public static void beforeUpdate(List<Quote> newLst , List<Quote> oldLst){
        Map<Id,Quote> oldMap = new Map<Id,Quote>(oldLst);
        Map<Id,Quote> newMap = new Map<Id,Quote>(newLst);
		List<Id> quoteIdLst = new List<Id>();
        
        for(Quote quote : newLst){
            if(quote.status != oldMap.get(quote.Id).status && quote.status != 'Customer Denied' ){
                quoteIdLst.add(quote.Id);
            }
        }
        
        if(quoteIdLst.size() == 0){
            return;
        }
        
        for(QuoteLineItem qli: [Select Id, Product2Id, Product2.isActive, QuoteId from QuoteLineItem where QuoteId in: quoteIdLst]){
            if(!qli.Product2.isActive){
                newMap.get(qli.QuoteId).addError('One or more product(s) is/are Inactive. Please mark current quote as \'Customer Denied\' and create a new Quote with active products.');
            }
        }
    }
}