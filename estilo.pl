#!/usr/bin/perl
# Recoge artículos completos de The Conversation (licencia CC BY-ND: texto sin cambios, con autor, enlace y contador)
# y titulares con extracto de otros medios (RSS públicos), con una foto libre por tema. Escribe estilo.json y completos.json
use strict; use warnings; use utf8;
use Encode qw(decode); use JSON::PP; use Time::Local qw(timegm);

# Medio, tema por defecto, foto por defecto, RSS
my @FUENTES = (
  ['Vitónica',      'Alimentación',   'comida',    'https://www.vitonica.com/index.xml'],
  ['CuídatePlus',   'Salud',          'salud',     'https://cuidateplus.marca.com/rss.xml'],
  ['Trendencias',   'Bienestar',      'bienestar', 'https://www.trendencias.com/index.xml'],
  ['La Vanguardia', 'Bienestar',      'bienestar', 'https://www.lavanguardia.com/rss/vivo.xml'],
  ['El Nuevo Día',  'Bienestar',      'bienestar', 'https://www.elnuevodia.com/arc/outboundfeeds/rss/category/estilos-de-vida/?outputType=xml'],
);
# Canales de The Conversation: tema, foto por defecto, canal
my @COMPLETOS = (
  ['Alimentación',     'comida',    'nutricion-55368'],
  ['Alimentación',     'comida',    'alimentacion-saludable-80496'],
  ['Alimentación',     'comida',    'cocina-111663'],
  ['Ejercicio',        'ejercicio', 'ejercicio-fisico-85003'],
  ['Mente y descanso', 'dormir',    'sueno-55115'],
  ['Mente y descanso', 'mente',     'estres-56855'],
  ['Mente y descanso', 'mente',     'psicologia-55149'],
  ['Familia',          'familia',   'crianza-96033'],
  ['Familia',          'familia',   'relaciones-de-pareja-71353'],
  ['Hogar',            'mascotas',  'mascotas-56854'],
);
my ($DIAS_C, $POR_CANAL) = (240, 5);
# Artículos serios que no encajan en una sección ligera
my $FUERA_C = qr/\btrata\b|v[ií]ctima|anonimato|inteligencia artificial|c[aá]ncer|autismo|epilepsia|provocar la muerte|trastorno|anorexia|bulimia|depresi/i;
# Tema según palabras del titular; gana la primera coincidencia
my @TEMAS = (
  ['mascotas',  'Hogar',          qr/\b(?:perr[oa]s?|gat[oa]s?|mascotas?)\b/i],
  ['dormir',    'Mente y descanso', qr/\b(?:dorm\w*|sueño|descans\w*|insomnio|siesta)\b/i],
  ['belleza',   'Moda y belleza', qr/\b(?:piel|pelo|cabello|melena|maquilla\w*|cremas?|perfumes?|uñas|sérum|peinados?|belleza|arrugas|canas|peluquer\w*)\b/i],
  ['moda',      'Moda y belleza', qr/\b(?:moda|looks?|vestid\w*|zapat\w*|bolsos?|botas|abrigos?|jers[eé]is?|pantal\w*|vaqueros|tendencias?|outfits?|estilismos?|estilistas?)\b/i],
  ['ejercicio', 'Ejercicio',      qr/\b(?:entren\w*|ejercicios?|gimnasio|músculos?|muscular|fuerza|correr|running|caminar|pilates|yoga|deporte|abdominal\w*|sentadillas?|flexiones|maratón)\b/i],
  ['comida',    'Alimentación',   qr/\b(?:recetas?|aliment\w*|desayun\w*|cenas?|cenar|com(?:er|ida|idas)|nutri\w*|frutas?|verduras?|pan|chef|cocin\w*|proteínas?|postres?|sopas?|vitaminas?|azúcar|café|aceite|turrón|dieta|platos?|langostinos?|mariscos?|cigalas|angulas|menús?|dulces?|vino)\b/i],
  ['familia',   'Familia',        qr/\b(?:parejas?|amor|hij[oa]s?|niñ[oa]s?|famili\w*|padres?|madres?|abuel[oa]s?|matrimonio|divorci\w*|crianza|suegr[oa]s?)\b/i],
  ['hogar',     'Hogar',          qr/\b(?:casa|hogar|limpi\w*|decora\w*|plantas?|salón|cocina|armarios?|ikea|lavadora)\b/i],
  ['salud',     'Salud',          qr/\b(?:salud|médic[oa]s?|doctor\w*|menopausia|corazón|hueso\w*|dent\w*|odont\w*|síntomas?)\b/i],
  ['mente',     'Mente y descanso', qr/\b(?:ansiedad|estrés|psic\w*|emoci\w*|feli[zc]\w*|depresi\w*|terapia|meditaci\w*|mental|soledad|autoestima|burnout)\b/i],
  ['navidad',   'Bienestar',      qr/\b(?:navid\w*|nochebuena|nochevieja|reyes magos|uvas)\b/i],
);
# Fuera: sucesos, promesas de salud engañosas, contenido adulto y publicidad de productos
my $EXCLUIR = qr/suicid|asesin|homicid|abus[oa]|violaci|agresi[oó]n|pederast|cad[aá]ver|hor[oó]scopo|loter[ií]a|milagro|cura (?:el|la|definitiva)|adelgaza|perder peso|perder barriga|quema(?:r)? grasa|kilos|sex(?:o|ual)|orgasm|er[oó]tic|vibrador|flechazo|rebaja|oferta|descuento|chollo|amazon|aliexpress|temu|por menos de|\d\s?(?:€|euros)|regalo perfecto|perfect[oa]s? para regalar|black friday/i;
my ($DIAS, $POR_FUENTE, $TOTAL) = (4, 8, 30);
my %MES; @MES{qw(jan feb mar apr may jun jul aug sep oct nov dec)} = 0..11;

sub zona { my $z = shift // ''; return 0 unless $z =~ /^([+-])(\d\d):?(\d\d)$/; return ($1 eq '-' ? -1 : 1) * ($2*3600 + $3*60) }
sub fecha {
  my $s = shift // '';
  if ($s =~ /(\d{1,2}) ([A-Za-z]{3})\w* (\d{4}) (\d\d):(\d\d)(?::(\d\d))?\s*(\S*)/ && exists $MES{lc $2}) {
    return eval { timegm($6||0,$5,$4,$1,$MES{lc $2},$3) - zona($7) };
  }
  if ($s =~ /(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)(?::(\d\d))?(?:\.\d+)?(\S*)/) {
    return eval { timegm($6||0,$5,$4,$3,$2-1,$1) - zona($7) };
  }
  return;
}
sub limpia {
  my $s = shift // '';
  $s =~ s/<!\[CDATA\[(.*?)\]\]>/$1/gs;
  for (1..2) {
    $s =~ s/&#x([0-9a-f]+);/chr hex $1/gie; $s =~ s/&#(\d+);/chr $1/ge;
    $s =~ s/&quot;/"/g; $s =~ s/&apos;/'/g; $s =~ s/&lt;/</g; $s =~ s/&gt;/>/g; $s =~ s/&nbsp;/ /g; $s =~ s/&amp;/&/g;
  }
  $s =~ s/<[^>]*>//g; $s =~ s/\s+/ /g; $s =~ s/^ | $//g;
  return $s;
}

sub corta {
  my ($s, $n) = @_;
  return $s if length $s <= $n;
  $s = substr($s, 0, $n); $s =~ s{\s+\S*$}{}; $s =~ s{[,;:.\s]+$}{};
  return "$s…";
}

# Deja solo formato de texto. Fotos y gráficos se quitan: no los cubre la licencia del artículo
sub cuerpo {
  my $s = shift;
  $s =~ s{<figure.*?</figure>}{}gs; $s =~ s{<img[^>]*>}{}g;
  $s =~ s{<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>}{
    my ($c, $e, $r) = ($1, lc $2, $3);
    if ($e eq 'a') { $c ? '</a>' : $r =~ /href="(https?:[^"<>\s]+)"/ ? qq(<a href="$1">) : '<a>' }
    elsif ($e =~ /^(?:p|h2|h3|h4|ul|ol|li|em|strong|blockquote|hr|br|sup|sub)$/) { "<$c$e>" }
    else { '' }
  }ge;
  $s =~ s{<p>\s*</p>}{}g; $s =~ s/\n\s*\n+/\n/g; $s =~ s/^\s+|\s+$//g;
  return $s;
}
# Quita un nivel de escape: el canal trae el artículo como HTML escapado
sub desescapa { my $s = shift; $s =~ s/&lt;/</g; $s =~ s/&gt;/>/g; $s =~ s/&quot;/"/g; $s =~ s/&#39;|&apos;/'/g; $s =~ s/&amp;/&/g; return $s }

my (@todo, %visto); my $ahora = time; my $bien = 0;
binmode STDERR, ':utf8';
my (@enteros, %texto);
for my $f (@COMPLETOS) {
  my ($tema, $foto, $canal) = @$f;
  open(my $p, '-|', 'curl', '-sfL', '-m', '25', '-A', 'Mozilla/5.0 (compatible; lector RSS)', "https://theconversation.com/topics/$canal/articles.atom") or next;
  my $x = do { local $/; <$p> }; close $p;
  if (!defined $x || $x !~ /<entry>/) { print STDERR "$canal: sin datos\n"; next }
  $x = decode('UTF-8', $x); my $n = 0;
  while ($x =~ /<entry>(.*?)<\/entry>/gs) {
    my $e = $1; last if $n >= $POR_CANAL;
    my ($t) = $e =~ /<title>(.*?)<\/title>/s; my ($l) = $e =~ /<link rel="alternate"[^>]*href="([^"]+)"/;
    my ($d) = $e =~ /<published>(.*?)</; my ($c) = $e =~ /<content[^>]*>(.*?)<\/content>/s; my ($r) = $e =~ /<summary>(.*?)<\/summary>/s;
    my @a = map { limpia($_) } $e =~ /<name>(.*?)<\/name>/gs;
    ($t, $r) = map { limpia($_) } $t, $r; my $h = fecha($d);
    next unless $e =~ /<rights>[^<]*Creative Commons/ && $h && @a && $c && ($l // '') =~ m{^https://theconversation\.com/[\w%-]+-(\d+)$};
    my $id = $1;
    next if $texto{$id} || $h > $ahora + 3600 || $h < $ahora - $DIAS_C*86400 || "$t $r" =~ $EXCLUIR || $t =~ $FUERA_C;
    $c = desescapa($c);
    next if $c =~ /<(?:iframe|script|table|audio|video)/i;      # el texto depende de un gráfico o vídeo
    next unless $c =~ m{counter\.theconversation\.com/content/$id/count};
    $c = cuerpo($c); (my $z = $c) =~ s/<[^>]+>/ /g; my $w = () = $z =~ /\S+/g;
    next if $w < 350 || (() = $z =~ /\b(?:de|que|los|las|una|para)\b/g) < $w/15;     # solo español
    my ($k) = grep { $t =~ $_->[2] } @TEMAS;
    $texto{$id} = { h=>$c, a=>\@a }; $visto{lc $t}++; $n++;
    push @enteros, { t=>$t, u=>$l, m=>'The Conversation', p=>$tema, k=>$k ? $k->[0] : $foto, f=>$h+0, r=>corta($r, 260), c=>$id+0, n=>int($w/200 + .5) };
  }
  print STDERR "$canal: $n completos\n";
}
for my $f (@FUENTES) {
  my ($medio, $tema, $foto, $url) = @$f;
  open(my $p, '-|', 'curl', '-sfL', '-m', '25', '-A', 'Mozilla/5.0 (compatible; lector RSS)', $url) or next;
  my $x = do { local $/; <$p> }; close $p;
  if (!defined $x || $x !~ /<item[ >]/) { print STDERR "$medio: sin datos\n"; next }
  $x = decode($x =~ /encoding=["']iso-8859-1/i ? 'iso-8859-1' : 'UTF-8', $x);
  my ($n, @i) = (0);
  while ($x =~ /<item[ >](.*?)<\/item>/gs) {
    my $e = $1;
    my ($t) = $e =~ /<title[^>]*>(.*?)<\/title>/s; my ($l) = $e =~ /<link[^>]*>(.*?)<\/link>/s;
    my ($d) = $e =~ /<(?:pubDate|dc:date)[^>]*>(.*?)<\//s;
    ($t, $l, $d) = map { limpia($_) } $t, $l, $d;
    my $h = fecha($d);
    my ($r) = $e =~ m{<description[^>]*>(.*?)</description>}s; $r = corta(limpia($r), 170);
    next unless length $t > 15 && $l =~ m{^https://[^\s"'<>]+$} && $h;
    next if $h > $ahora + 3600 || $h < $ahora - $DIAS*86400 || "$t $r" =~ $EXCLUIR;
    my ($k) = grep { $t =~ $_->[2] } @TEMAS;
    push @i, { t=>$t, u=>$l, m=>$medio, p=>$k ? $k->[1] : $tema, k=>$k ? $k->[0] : $foto, f=>$h+0, r=>$r };
  }
  for my $o (sort { $b->{f} <=> $a->{f} } @i) {
    next if $visto{lc $o->{t}}++; push @todo, $o; last if ++$n >= $POR_FUENTE;
  }
  $bien++; print STDERR "$medio: $n\n";
}
# Si casi todo falla, se conserva el archivo anterior
die "Muy pocos titulares; no se cambia nada\n" if ($bien < 2 || @todo < 5) && @enteros < 10;
@todo = sort { $b->{f} <=> $a->{f} || $a->{t} cmp $b->{t} } @todo;
splice @todo, $TOTAL if @todo > $TOTAL;
# Primero los artículos completos, del más nuevo al más antiguo
@enteros = sort { $b->{f} <=> $a->{f} || $a->{t} cmp $b->{t} } @enteros;
@todo = (@enteros, @todo);

# Fotos elegidas a mano por tema (fotos.json). No se repite ninguna: sin foto libre, la página pone una portada de color
my %F;
if (open(my $q, '<', 'fotos.json')) { local $/; push @{$F{$_->{t}}}, $_ for @{(eval { JSON::PP->new->utf8->decode(<$q>) }) || []} }
my %usada;
for my $o (@todo) {
  my $g = $F{delete $o->{k}} or next; my $h = 0; $h = ($h*31 + ord) % 65521 for split //, $o->{u};
  for my $j (0..$#$g) {
    my $s = $g->[($h+$j) % @$g]; next if $usada{$s->{i}}++;
    $o->{x} = { map { $_ => $s->{$_} } qw(i a l w) }; last;
  }
}
print STDERR 'Con foto: ', scalar(grep { $_->{x} } @todo), ' de ', scalar(@todo), "\n";
open(my $o, '>', 'estilo.json') or die $!;
print $o JSON::PP->new->utf8->canonical->encode({ actualizado => $ahora, noticias => \@todo }); close $o;
if (@enteros) { open(my $q, '>', 'completos.json') or die $!; print $q JSON::PP->new->utf8->canonical->encode(\%texto); close $q }
