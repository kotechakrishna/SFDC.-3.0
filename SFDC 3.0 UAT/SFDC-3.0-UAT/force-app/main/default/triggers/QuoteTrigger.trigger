trigger QuoteTrigger on Quote (before insert,before update,after insert,after update,after delete,before delete) {
 new MetadataTriggerHandler().run();
      /*
    if(Trigger.isAfter && Trigger.isInsert){
        QuoteHandler.handleAfterInsert(Trigger.new);
        //QuoteHandler.syncQuote(JSON.serialize(Trigger.new));
    }
    
    /*Map<Id, Id> quoteMap = new Map<Id, Id>();
    for(Quote currentQuote : Trigger.New){
        if (currentQuote.Name.endsWith('_Ver1')) {
            quoteMap.put(currentQuote.Id, currentQuote.OpportunityId);
        }
    }*/
    
    //QuoteHandler.syncQuote(quoteMap);
    
}