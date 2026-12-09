public without sharing class IntegrationSetup {
    
    public static final string ORDER_SUCCESS_STATUS = 'Sales Order Creation in Progress';
    public static final string ORDER_SUCCESS_RESPONSE = 'Opportunity updated in SAP';
    public static final string NDP_OPP_TRANSC_TYPE = 'ZNPD';
    public static final string VALID = 'valid';
    public static final string INVALID = 'field(s) must be populated before syncing the record.';
    
      public static string checkMandatoryFields(sObject obj){
        String strReturn;
        String reqFields;
        Boolean isValid = true;
          
        List<Schema.FieldSetMember> fields ;
          List<String> fieldLst =new List<String>();
        switch on obj{
            when Account a{                
               fields = Schema.SObjectType.Account.fieldSets.getMap().get('Validation_fields').getFields();				              
            }
            when Dispatch__c d{
              fields = Schema.SObjectType.Dispatch__c.fieldSets.getMap().get('Validation_fields').getFields();			
            }
            when Order__c o{
              fields = Schema.SObjectType.Order__c.fieldSets.getMap().get('Validation_fields').getFields();			
            }
            When Quote q{
               fields = Schema.SObjectType.Quote.fieldSets.getMap().get('Validation_fields').getFields();			
            }
        }
          
          for(Schema.FieldSetMember field:fields){  
              if(field.getFieldPath().contains('.')){
                  if(parse(field.getFieldPath(),obj)){
                      isValid = false;
                      reqFields+= ' '+field.getLabel()+',';
                  }else{
                      continue;
                  }
              }else{
                   if( obj.get(field.getFieldPath())!=null){
                          continue;
                        }else{
                            isValid = false;
                            reqFields+= ' '+field.getLabel()+',';
                        }
              }
          }        
          
          if(!isValid && reqFields!=null){              
              strReturn= reqFields.removeStart('null ').removeEnd(',') +' '+ INVALID;
          }else{
              strReturn = VALID;
          }
       
        return strReturn;
    }
    
    //method checks the fields in case
    public static Boolean parse(String fieldPath, sobject Obj){
        Boolean isNull=false;
        sObject sObj = Obj;
        List<String> strLst = fieldPath.split('\\.');
        for(Integer i =0; i<strLst.size();i++){
            if(i!=strLst.size()-1){
                String field = strLst[i];
               sObj = sObj.getSobject(field);
            }else if(i == strLst.size()-1){
                String field = strLst[i];
                isNull = sObj.get(field)==null?true:false;
            }
        }
        
        return isNull;
    }
}