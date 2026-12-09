trigger OpportunityTrigger on Opportunity (before insert,
    before update, 
    before delete, 
    after insert, 
    after update, 
    after delete,
	after undelete) {
        if(Trigger.isUpdate){
            for(Opportunity opp : Trigger.new){
            	System.debug('Opp: ' + opp.amount + ' | ' + opp.id);    
            }
            
        }
	new MetadataTriggerHandler().run();
	
}