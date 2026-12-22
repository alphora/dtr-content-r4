library ASLPCrdOrderLOBMatchLogic version '0.1.0'

using USCore version '7.0.0'
using FHIR version '4.0.1'

include ASLPContext version '0.1.0' called Ctx
include hl7.fhir.uv.cql.FHIRHelpers version '4.0.1'

context Patient

// CRD-3_2
define "Title":
  'Prior Auth Evaluation'

// CRD-3_2
define "Description":
  'Information related to whether a service is covered, not covered or requires prior auth submission'

// CRD-3_2
define "Qualification":
  'Line of Business Mismatch. Prior authorization submission is required.'

// CRD-3_2
define "Detail Text":
  'Line Of Business Mismatch'

// CRD-3_2
// define "Detail Debugging":
//   '"Is OrderLOBMatch"=' + Ctx.NewLine + ToString("Is OrderLOBMatch")  + Ctx.NewLine +
//   '  - "Matching Organizations by Name".npi()=' + Ctx.NewLine + Combine("Matching Organizations by Name".npi(), ',')  + Ctx.NewLine +
//   '  - "Provider References by Coverage.payor"=' + Ctx.NewLine + Combine("Provider References by Coverage.payor", ',')  + Ctx.NewLine +
//   '  - "Provider Organizations by Coverage.payor".npi()=' + Ctx.NewLine + Combine("Provider Organizations by Coverage.payor".npi(), ',')  + Ctx.NewLine +
//   '  - "Payor Organizations by Coverage.payor".npi()=' + Ctx.NewLine + Combine("Payor Organizations by Coverage.payor".npi(), ',')  + Ctx.NewLine

// CRD-3_2
define function "CoverageExtension"(requestItem Choice<FHIR.NutritionOrder, FHIR.ServiceRequest, FHIR.DeviceRequest, FHIR.MedicationRequest, FHIR.CommunicationRequest, FHIR.VisionPrescription, FHIR.Appointment, FHIR.Task>):
  Ctx."ExtensionPriorAuthNeeded"(requestItem, 'conditional', 'auth-needed', 'auth-needed', "Detail Text", "Qualification", 'Warning')

define "Is OrderLOBMatch":
  exists("Matching Identifier Or SubscriberId")

define "Not OrderLOBMatch":
  not ("Is OrderLOBMatch")

define "Matching Identifier Or SubscriberId":
  "Matching Provider Payor Identifier" 
  union "Matching Provider Payor SubscriberId"

define "Matching Provider Payor Identifier":
  "Payor Coverage Identifiers" PayIdentifier 
    where exists ("Provider Coverage Identifiers" ProvIdentifier
      where "Coverages Match On Member Number"(PayIdentifier, ProvIdentifier)
    )

define "Matching Provider Payor SubscriberId":
  "Provider Coverage SubscriberIds" ProvSubscribId
    with "Payor Coverage SubscriberIds" PaySubscribId
    such that ProvSubscribId = PaySubscribId

// Coverage.identifier
define "Provider Coverage Identifiers":
  flatten(Ctx."Provider"."Coverages" C 
    where "Coverage Is Active And Within Validity Period"(C)
      and "Coverage Identifier Type Is Member Number"(C)
    return C.identifier
  )

define "Payor Coverage Identifiers":
  flatten(Ctx."Payor"."Coverages" C 
    where "Coverage Is Active And Within Validity Period"(C)
      and "Coverage Identifier Type Is Member Number"(C)
    return C.identifier
  )

// Coverage.subscriberId
define "Provider Coverage SubscriberIds":
  Ctx."Provider"."Coverages" C 
    where "Coverage Is Active And Within Validity Period"(C)
  return C.subscriberId

define "Payor Coverage SubscriberIds":
  Ctx."Payor"."Coverages" C 
    where "Coverage Is Active And Within Validity Period"(C)
  return C.subscriberId

// If more than one active Payor Coverage matches, narrow down the results by comparing Coverage.class[type in {'plan', 'group'}].value
define "Coverages For Matches":
  [Coverage] C
    where exists "Matching Provider Payor Identifier"
    or exists "Matching Provider Payor SubscriberId"
    
define "Narrowed Matching Payor Provider Coverages":
  if (
    Count("Matching Identifier Or SubscriberId") > 1 
      and exists "Class Matching Payor Coverages"("Coverages For Matches")
  ) then 
    "Class Matching Payor Coverages"("Coverages For Matches")
  else
    "Matching Identifier Or SubscriberId"

// Functions
define function "Coverage Is Active And Within Validity Period"(C FHIR.Coverage)
returns Boolean:
  C.status.value = 'active'
    and (C.period."start" is null or date from C.period."start".value <= Today())
    and (C.period."end" is null or date from C.period."end".value >= Today())

define function "Coverages Match On Member Number"(PayIdentifier FHIR.Identifier, ProvIdentifier FHIR.Identifier)
returns Boolean:
  PayIdentifier.value.value = ProvIdentifier.value.value

define function "Coverage Identifier Type Is Member Number"(C FHIR.Coverage)
returns Boolean:
  exists (C.identifier I 
    where exists (I.type.coding c
      where c.system.value = 'http://terminology.hl7.org/CodeSystem/v2-0203'
      and c.code.value = 'MB'
    )
  )

define function "Class Matching Payor Coverages"(Coverages List<FHIR.Coverage>)
returns List<FHIR.Coverage>:
  from
    Coverages C,
    Ctx."Provider"."Coverages" ProviderCoverages,
    Ctx."Payor"."Coverages" PayorCoverages
  where exists "Matching Identifier Or SubscriberId"
    and exists ((C.class.type.coding) cd
      where cd.code.value in {'plan', 'group'}
      and exists ((ProviderCoverages.class.type.coding) cd2 
        where cd2.code.value in {'plan', 'group'}
        and ProviderCoverages.class.value.value = C.class.value.value
      )
      and exists ((PayorCoverages.class.type.coding) cd3 
        where cd3.code.value in {'plan', 'group'}
        and PayorCoverages.class.value.value = C.class.value.value
      )
    )
  return C