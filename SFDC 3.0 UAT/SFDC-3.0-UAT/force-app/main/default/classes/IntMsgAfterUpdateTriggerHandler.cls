public class IntMsgAfterUpdateTriggerHandler implements TriggerAction.Afterupdate{
    
    //In afterUpdate method , we are processing the trigger.oldmap and trigger.newmap values 
    //and storing records in map when Status is Responded
    
    public static void afterUpdate(List<IntgMsg__c> newList,List<IntgMsg__c> oldList){
        System.debug('IntMsgAfterUpdateTriggerHandler afterUpdate');
        //Map to store Trigger.OldMap
        System.debug('Newlsit' +newList);
        System.debug('oldlsit' +oldList);
        Map<Id,IntgMsg__c>OldRecordsMap=New Map<Id,IntgMsg__c>(oldList);
        
        
        List<String>servNames = New List<String>();
        
        List<String>BUNames =New List<String>(); 
        
        Map<Id,IntgMsg__c>IntList=New Map<Id,IntgMsg__c>();
        
        for (IntgMsg__c inte : newList) {
            system.debug('inte'+inte.status__c);
            system.debug('OldRecordsMap.get(inte.id).Status__'+OldRecordsMap.get(inte.id).Status__c);
            system.debug('inte'+inte.Svc__c);
            system.debug('inte'+inte.BU__c);
            system.debug('inte'+inte.status__c);
            if (inte.Status__c == GlobalConstants.INT_MSG_Status_Responded && inte.Status__c != OldRecordsMap.get(inte.id).Status__c){
                system.debug('inte'+inte);
                
                servNames.add(inte.Svc__c);
                BUNames.add(inte.BU__c);
                IntList.put(inte.id,inte);
                
            }
        }
        system.debug('servNames'+servNames);
        system.debug('BUNames'+BUNames);
        system.debug('IntListIntList'+IntList);
        //checking whenther IntList empty or not
        if(!IntList.isEmpty()){
            
         //   IntegrationMessageResponseProcesser.responseProcesser(IntList,servNames,BUNames);
            
        }
    }  
}