import { useEffect, useRef, useState } from 'react';
import { AccessibilityInfo, AppState, Platform, Pressable, ScrollView, StatusBar, StyleSheet, Text, View } from 'react-native';
import { SafeAreaProvider, SafeAreaView } from 'react-native-safe-area-context';
import { demoCategory, previewQuote, type Decision, type DemoQuote } from '../../packages/contracts/demo';
import { requestQuote, useSimulatorApi } from './simulator';

const money = (cents: number) => '$' + (cents / 100).toFixed(2);
const label = { pending: 'Ready to review', accepted: 'Approved', declined: 'Declined', expired: 'Expired', withdrawn: 'Withdrawn' };
const loadingMessage = 'Loading the simulator offer…';
const errorMessage = 'Couldn’t confirm the current offer.';
const changedMessage = 'The previous offer changed. Review the current offer before deciding.';

function Action({ title, onPress, quiet = false, disabled = false }: {
  title: string; onPress: () => void; quiet?: boolean; disabled?: boolean;
}) {
  return (
    <Pressable accessibilityRole="button" accessibilityState={{ disabled }} disabled={disabled}
      onPress={onPress} style={({ pressed }) => [s.action, quiet && s.secondary, (pressed || disabled) && s.dim]}>
      <Text style={[s.actionText, quiet && s.secondaryText]}>{title}</Text>
    </Pressable>
  );
}

function Detail({ name, value }: { name: string; value: string }) {
  return <View style={s.detail}><Text style={s.caption}>{name}</Text><Text style={s.value}>{value}</Text></View>;
}

function OfferInbox() {
  const [quote, setQuote] = useState<DemoQuote | null>(() => useSimulatorApi ? null : previewQuote(Date.now()));
  const [reviewingOfferId, setReviewingOfferId] = useState<string | null>(null);
  const [offerChanged, setOfferChanged] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(false);
  const [now, setNow] = useState(Date.now);
  const activeRequest = useRef(false);

  async function sync(action?: { decision: Decision; offerId: string }) {
    if (activeRequest.current) return;
    activeRequest.current = true;
    setBusy(true);
    setError(false);
    try {
      const current = await requestQuote(action);
      setQuote(current);
      if (action) setOfferChanged(current.offerId !== action.offerId && current.status === 'pending');
      setReviewingOfferId(reviewed => !action && current.status === 'pending' && reviewed === current.offerId ? reviewed : null);
    } catch {
      setError(true);
    } finally {
      activeRequest.current = false;
      setBusy(false);
    }
  }

  useEffect(() => {
    if (useSimulatorApi) void sync();
    const wake = AppState.addEventListener('change', state => {
      if (state === 'active') {
        setNow(Date.now());
        if (useSimulatorApi) void sync();
      }
    });
    return () => wake.remove();
  }, []);

  const announcement = error ? errorMessage : busy && !quote ? loadingMessage : offerChanged ? changedMessage : '';
  useEffect(() => {
    if (Platform.OS === 'ios' && announcement) AccessibilityInfo.announceForAccessibility(announcement);
  }, [announcement]);

  useEffect(() => {
    if (quote?.status !== 'pending') return;
    const delay = Math.max(0, Date.parse(quote.expiresAt) - Date.now());
    const timer = setTimeout(() => setNow(Date.now()), delay + 1);
    return () => clearTimeout(timer);
  }, [quote]);

  const status = quote?.status === 'pending' && Date.parse(quote.expiresAt) <= now ? 'expired' : quote?.status;
  const reviewingPending = quote && reviewingOfferId === quote.offerId && status === 'pending';
  function decide(decision: Decision) {
    if (!quote || quote.status !== 'pending' || error) return;
    if (useSimulatorApi) { void sync({ decision, offerId: quote.offerId }); return; }
    const expired = Date.parse(quote.expiresAt) <= Date.now();
    setQuote({ ...quote, status: expired ? 'expired' : decision === 'accept' ? 'accepted' : 'declined' });
    setReviewingOfferId(null);
  }

  return (
    <SafeAreaView style={s.safe}>
      <StatusBar barStyle="dark-content" />
      <ScrollView contentContainerStyle={s.content}>
        <View style={s.top}><Text style={s.wordmark}>Molterra</Text><Text style={s.mode}>{useSimulatorApi ? 'Simulator demo' : 'Offline demo'}</Text></View>
        {reviewingPending ? <>
          <Pressable accessibilityRole="button" onPress={() => setReviewingOfferId(null)} style={s.back}>
            <Text style={s.link}>‹  Inbox</Text>
          </Pressable>
          <Text accessibilityRole="header" style={s.title}>Review offer</Text>
          <Text style={s.intro}>Choose whether to share this sample purchase category.</Text>
          <View style={s.feature}>
            <Text style={s.featureCaption}>Purchase category</Text>
            <Text style={s.featureValue}>{demoCategory[0].toUpperCase() + demoCategory.slice(1)}</Text>
          </View>
          <Detail name="Recipient" value={quote.terms.recipient} />
          <Detail name="Purpose" value={quote.terms.purpose} />
          <Detail name="Category retention" value={quote.terms.retentionDays + ' days from approval'} />
          <Detail name="Simulated reward" value={money(quote.rewardCents) + ' USD'} />
          <Detail name="Offer expires" value={new Date(quote.expiresAt).toLocaleString()} />
          <View style={s.buttons}>
            <Action title={'Approve for ' + money(quote.rewardCents)} disabled={busy || error} onPress={() => decide('accept')} />
            <Action title="Decline offer" quiet disabled={busy || error} onPress={() => decide('decline')} />
          </View>
        </> : <>
          <Text accessibilityRole="header" style={[s.title, s.inboxTitle]}>Offer inbox</Text>
          <View style={s.balance}>
            <Text style={s.balanceCaption}>Simulated earnings</Text>
            <Text style={s.balanceValue}>{money(quote?.status === 'accepted' ? quote.rewardCents : 0)}</Text>
            <Text style={s.balanceFoot}>USD · Demo credits only</Text>
          </View>
          {quote && status && <View style={s.card}>
            <Text style={s.mode}>{label[status]}</Text>
            <Text accessibilityRole="header" style={s.cardTitle}>Purchase category</Text>
            <Text style={s.intro}>{status === 'pending'
              ? 'Molterra offers ' + money(quote.rewardCents) + ' for one sample category.'
              : status === 'accepted' ? (useSimulatorApi ? 'You approved the sample category. Your demo credit is recorded.'
                : 'You approved the sample category and earned ' + money(quote.rewardCents) + ' in this preview.')
              : status === 'declined' ? 'You declined this offer. The category was withheld.'
              : status === 'withdrawn' ? 'The purchase was refunded, so this offer was withdrawn.'
              : 'The offer expired before a decision was recorded.'}</Text>
            {offerChanged && status === 'pending' && <Text accessibilityLiveRegion="polite" style={s.intro}>{changedMessage}</Text>}
            {status === 'pending' && <Action title="Review offer" onPress={() => {
              setOfferChanged(false);
              setReviewingOfferId(quote.offerId);
            }} disabled={busy || error} />}
          </View>}
          {busy && !quote && <Text accessibilityLiveRegion="polite" style={s.intro}>{loadingMessage}</Text>}
        </>}
        {error && <View style={s.card} accessibilityLiveRegion="polite">
          <Text style={s.value}>{errorMessage}</Text>
          <Text style={s.intro}>Check the local simulator API, then reload to see the recorded decision.</Text>
          <Action title="Reload offer" quiet onPress={() => void sync()} disabled={busy} />
        </View>}
      </ScrollView>
    </SafeAreaView>
  );
}

export default function App() {
  return <SafeAreaProvider><OfferInbox /></SafeAreaProvider>;
}

const ink = '#17382f';
const s = StyleSheet.create({
  safe: { flex: 1, backgroundColor: '#f7f6f0' },
  content: { paddingHorizontal: 24, paddingBottom: 36, width: '100%', maxWidth: 580, alignSelf: 'center' },
  top: { paddingVertical: 16, borderBottomWidth: 1, borderColor: '#d5d9cc', flexDirection: 'row', flexWrap: 'wrap', alignItems: 'center', justifyContent: 'space-between', gap: 8 },
  wordmark: { fontFamily: 'Georgia', fontSize: 25, color: ink },
  mode: { color: '#435e4b', fontWeight: '600', fontSize: 14 },
  title: { color: ink, fontFamily: 'Georgia', fontSize: 43, lineHeight: 52, marginBottom: 12 },
  inboxTitle: { marginTop: 30 },
  intro: { color: '#42564c', fontSize: 17, lineHeight: 25, marginBottom: 16 },
  balance: { backgroundColor: ink, borderRadius: 18, padding: 24, marginVertical: 10 },
  balanceCaption: { color: '#d5e7d8', fontSize: 16, fontWeight: '600' },
  balanceValue: { color: '#f7faed', fontFamily: 'Georgia', fontSize: 54, marginVertical: 4 },
  balanceFoot: { color: '#d5e7d8', fontSize: 14 },
  card: { marginTop: 12, padding: 21, borderColor: '#ccd4c6', borderWidth: 1, borderRadius: 18, backgroundColor: '#fffef9' },
  cardTitle: { fontFamily: 'Georgia', fontSize: 28, color: ink, marginVertical: 10 },
  feature: { backgroundColor: '#e1eadc', borderRadius: 14, padding: 18, marginBottom: 8 },
  featureCaption: { color: '#415749', fontSize: 14 }, featureValue: { fontFamily: 'Georgia', color: ink, fontSize: 31, marginTop: 4 },
  detail: { paddingVertical: 11, borderBottomWidth: 1, borderColor: '#d9ded3' },
  caption: { color: '#4b6054', fontSize: 14, marginBottom: 3 }, value: { color: ink, fontSize: 17, fontWeight: '600' },
  back: { minHeight: 44, justifyContent: 'center', alignSelf: 'flex-start', marginTop: 8 },
  link: { color: ink, fontSize: 17 }, buttons: { marginTop: 20, gap: 8 },
  action: { backgroundColor: ink, paddingHorizontal: 16, paddingVertical: 13, borderRadius: 12, alignItems: 'center', justifyContent: 'center', minHeight: 48 },
  actionText: { color: '#ffffff', fontSize: 17, fontWeight: '600' },
  secondary: { backgroundColor: 'transparent', borderWidth: 1, borderColor: '#a4b4a5' },
  secondaryText: { color: ink }, dim: { opacity: 0.6 },
});
