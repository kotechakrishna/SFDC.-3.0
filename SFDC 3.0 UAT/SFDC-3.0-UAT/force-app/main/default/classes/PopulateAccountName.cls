public without sharing  class PopulateAccountName implements TriggerAction.beforeInsert{
    public static void beforeInsert(List<Quote> quoLst){ 
        Map<Quote,Id> quoOppIdMap = new Map<Quote,Id>();
        for(Quote q: quoLst){
            quoOppIdMap.put(q,q.OpportunityId);
        }
        
        Map<Id,Opportunity> oppIdMap = new Map<Id,Opportunity>([Select Id,Account__c from Opportunity where Id IN: quoOppIdMap.values()]);
        
        for(Quote q: quoLst){
            if(oppIdMap.containsKey(q.OpportunityId) && oppIdMap.get(q.OpportunityId).Account__c!=null){
                q.Account_Name__c = oppIdMap.get(q.OpportunityId).Account__c;
            }
        }
    }
}