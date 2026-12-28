# ClearPass — Consolidated response after Wi-Fi configuration review

**Subject: RE: ClearPass – Review of Wi-Fi configurations and PKI prerequisites**

Hi Hassen, all,

Thank you for sharing the existing Wi-Fi configurations.

The information provided is sufficient to progress with PKI preparation and identify the main dependencies. However, the document describes the source environment; the target configuration still requires joint validation.

## Corporate Wi-Fi

The inventory confirms that the ELKEM corporate SSID uses EAP-TLS at several sites, while other SSIDs use PSK or web authentication. Device certificate requirements should therefore apply to the relevant EAP-TLS profiles, rather than all Wi-Fi networks.

We can proceed with preparing:

- The dedicated AD CS server certificate template for the two confirmed ClearPass appliance FQDNs.
- The device certificate requirements for Cloud PKI/SCEP.
- The trusted certificate and corporate Wi-Fi profiles, in coordination with François.

Deloitte has already specified the Intune Device ID, `{{DeviceId}}`, in the certificate SAN URI. The remaining confirmation concerns its exact encoding and the corresponding ClearPass attribute mapping.

## Guest Wi-Fi and DNS

The configuration references an existing Guest portal hostname and an associated certificate/trustpoint. This introduces a separate dependency from the two ClearPass appliance certificates.

Could the network/ClearPass team confirm:

- Whether this hostname will be retained or replaced in the target environment.
- Which component terminates the Guest HTTPS connection: the wireless controller, ClearPass, or another component.
- The target DNS resolution, certificate ownership and certificate trust requirements for unmanaged guest devices.
- Any changes required to redirection URLs and portal configuration.

The absence of device certificate requirements for Guest Wi-Fi does not remove these portal certificate and DNS dependencies.

## RADIUS migration and site coverage

The document references several source RADIUS server groups. Please confirm the target server mapping, failover order and required network changes for each site.

We also retain the separate review for HKG and the clarification that no Wi-Fi is currently deployed at LOS and LEV.

## Readiness and testing

We acknowledge the requirement for two prepared test devices per applicable site, available at least seven days before migration. Readiness depends on the BSS image, Intune enrollment, device certificates, Wi-Fi profiles and target network configuration.

I will confirm the AD CS and RADIUS template availability date once the infrastructure deployment status, CA configuration, CRL/AIA publication and CSR signing test have been validated. Cloud PKI/device certificate readiness will be tracked as a separate milestone.

I suggest a short alignment session with Deloitte, François, the PKI team and cybersecurity to approve the target design, assign the remaining actions and agree on delivery dates.

Best regards,  
Mounir

---

## Review status

This consolidated draft updates the earlier response following review of the readable screenshots of the source Wi-Fi inventory and configuration. It does not certify the full attachment or unreadable configuration pages.

- Source network configurations are evidence of the existing environment, not an approved target design.
- The existing Guest portal FQDN, internal server addresses, PSKs and configuration extracts are intentionally omitted from this repository copy. Refer to the original attachment in the approved project workspace for exact values.
- No implementation date is committed, no email has been sent and no infrastructure or certificate changes have been performed by publication.
- CSR signing, certificate issuance, identifier encoding, Intune authorization, DNS/portal changes and end-to-end testing remain subject to validation.
- The earlier draft remains available in [ClearPass-Certificates-Intune-Response-EN.md](ClearPass-Certificates-Intune-Response-EN.md).
