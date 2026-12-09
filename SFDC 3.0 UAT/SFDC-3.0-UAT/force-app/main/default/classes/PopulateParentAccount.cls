public without sharing class PopulateParentAccount implements TriggerAction.BeforeInsert{
    public static void beforeInsert(List<Opportunity> oppLst){ 
        Map<Opportunity,Id> oppAccIdMap = new Map<Opportunity,Id>();
        for(Opportunity opp: oppLst){
            oppAccIdMap.put(opp,opp.AccountId);
        }
        
        Map<Id,Account> accIdMap = new Map<Id,Account>([Select Id,ParentId from Account where Id IN: oppAccIdMap.values()]);
        
        for(Opportunity opp: oppLst){
            if(accIdMap.containsKey(opp.AccountId) && accIdMap.get(opp.AccountId).ParentId!=null){
                opp.Account__c = accIdMap.get(opp.AccountId).ParentId;
            }
        }
    }
}