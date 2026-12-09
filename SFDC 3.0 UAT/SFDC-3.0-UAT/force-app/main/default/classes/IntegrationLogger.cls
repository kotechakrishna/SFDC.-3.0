public without sharing class IntegrationLogger {

    public static IntgMsg__c logIntegration(
        String Id,
        String reqBody, 
        String resBody,
        String execType,
        Boolean inBound,
        Boolean outBound, 
        String Name,
        Boolean isProcessed,
        String obj,
        String recIds,
    	String status,
    	String apistatus){
            IntgMsg__c intg= new IntgMsg__c();
            try{
                String request = reqBody!=null?reqBody:'';
                String response = resBody!=null?resBody:'';
                String recId =  recIds!=null?recIds:'';                
                
                intg.Id = Id;
                intg.Req__c = request!='' && request.length()>=32768? request.left(32765) + '...':request;
               // intg.Resp__c = response!=null && response.length()>32768? JSON.serializePretty(response) + '...':JSON.serializePretty(response) ;
               intg.Resp__c = response!=null && response.length()>=32768? response.left(32765) + '...':response ;
                intg.ExecType__c = execType;
                intg.Inbound__c = inBound;
                intg.Outbound__c = outBound;
                intg.Name = Name;
                intg.IsProcessed__c = isProcessed;
                intg.RefObj__c = obj;
                intg.ReqGenTime__c = Datetime.Now();
                intg.RespGenTime__c =  Datetime.Now();
                intg.Upsert_Record_Ids__c = recId!=null && recId.length() >= 254?recId.left(251)+'...':recId;
                intg.Status__c = status;
                intg.APIStatus__c = apistatus;
                
                upsert intg;
            }catch(System.NullPointerException npe){
                npe.setMessage('Null error is encountered while inserting Integration log in line number :'+npe.getLineNumber());
                
                ExceptionLogger.logException(npe);
            }catch(System.DmlException dE){
                
                dE.setMessage('An error occured while upserting the integration log. Please contact with Administrator.');
                ExceptionLogger.logException(de);
            }
                         
			 return intg;             
    }
    
    public static IntgMsg__c updateIntegrationLog(IntgMsg__c intg){
        try{            
            intg.Req__c = intg.Req__c!='' && intg.Req__c.length()>=32768? intg.Req__c.left(32760) + '...':intg.Req__c;
            intg.Resp__c = intg.Resp__c!=null && intg.Resp__c.length()>=32768? intg.Resp__c.left(32760) + '...':intg.Resp__c ;
            upsert intg;            
           
        }catch(System.NullPointerException npe){
            
            npe.setMessage('Null error is encountered while inserting Integration log in line number :'+npe.getLineNumber());
            ExceptionLogger.logException(npe);
        }catch(System.DmlException dE){
           
            dE.setMessage('An error occured while upserting the integration log. Please contact with Administrator.');
             ExceptionLogger.logException(de);
        }
        
         return intg;
    }
}