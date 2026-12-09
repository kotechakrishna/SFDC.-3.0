//Purpose: Handler Trigger for the TriggerFramework.
//Description:   Integration message Trigger 
trigger IntegrationMessageTrigger on IntgMsg__c ( 
  before insert,
  after insert,
  before update,
  after update,
  before delete,
  after delete,
  after undelete) {
    
   new MetadataTriggerHandler().run();
}